pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Services
import "SysmonCatalog.js" as Catalog
import "SysmonDevices.js" as Devices
import "Drives.js" as Drives
import "../Common/Format.js" as Format

// Holds the dgop modules, drive data and GPU ids its metrics need while active, and turns the metrics into rows.
QtObject {
    id: root

    property var metrics: []
    property int rangeSeconds: 60
    property string charts: "none"
    property bool processes: false
    property string processSort: "cpu"
    property int processCount: 3
    property bool system: false
    property bool active: false

    // Rebuilt once per sample: a sample assigns many DgopService properties one by one.
    property var rows: []

    readonly property var topProcesses: {
        if (!active || !processes)
            return [];
        const field = processSort === "memory" ? "memoryKB" : "cpu";
        return (DgopService.processes || []).slice().sort((a, b) => (b[field] || 0) - (a[field] || 0)).slice(0, processCount);
    }

    readonly property var modules: Catalog.modulesFor(metrics, {
        processes: processes,
        system: system
    })

    readonly property var dgopModules: root.modules.filter(m => m !== "power" || (DgopService.isModuleAvailable("power") && !BatteryService.usePreferred))

    readonly property Ref dgopRef: Ref {
        service: DgopService
        modules: root.dgopModules
        active: root.active && root.dgopModules.length > 0
    }

    readonly property Ref driveRef: Ref {
        service: DriveService
        active: root.active && Catalog.needsDrives(root.metrics)
    }

    readonly property var gpuIds: {
        if (!active)
            return [];
        const ids = [];
        for (const m of metrics || []) {
            if (!m.on || Catalog.typeOf(m.device) !== "gpu")
                continue;
            const g = SysmonService.gpuFor(SysmonService.parseKey(m.device).id);
            if (g?.pciId && ids.indexOf(g.pciId) < 0)
                ids.push(g.pciId);
        }
        return ids;
    }
    property var heldGpuIds: []

    readonly property Connections dgopEvents: Connections {
        target: DgopService
        enabled: root.active
        function onStatsUpdated() {
            root.scheduleRebuild();
        }
        function onAvailableGpusChanged() {
            root.scheduleRebuild();
        }
    }

    readonly property Connections driveEvents: Connections {
        target: DriveService
        enabled: root.active
        function onDrivesChanged() {
            root.scheduleRebuild();
        }
    }

    readonly property string primaryConnection: NetworkService.primaryConnection
    readonly property bool hasPower: modules.indexOf("power") >= 0
    readonly property bool powerFallback: hasPower && (!DgopService.isModuleAvailable("power") || BatteryService.usePreferred) && BatteryService.batteryAvailable
    readonly property Ref batteryRef: Ref {
        service: BatteryService
        active: root.active && root.powerFallback
    }
    readonly property bool batteryPluggedIn: hasPower && BatteryService.isPluggedIn
    readonly property bool batteryCharging: hasPower && BatteryService.isCharging
    readonly property bool preferredPower: hasPower && BatteryService.usePreferred
    readonly property real fallbackPowerRate: ((!DgopService.powerAvailable || DgopService.powerWatts === null || BatteryService.usePreferred) && hasPower) ? BatteryService.signedChangeRate : 0
    property bool _ready: false

    function handlePowerTransition() {
        if (!_ready)
            return;
        if (active && hasPower && DgopService.isModuleAvailable("power") && !BatteryService.usePreferred)
            DgopService.refreshPower(() => scheduleRebuild());
        else
            scheduleRebuild();
    }

    onActiveChanged: scheduleRebuild()
    onPrimaryConnectionChanged: scheduleRebuild()
    onFallbackPowerRateChanged: scheduleRebuild()
    onBatteryPluggedInChanged: handlePowerTransition()
    onBatteryChargingChanged: handlePowerTransition()
    onPreferredPowerChanged: handlePowerTransition()
    onMetricsChanged: scheduleRebuild()
    onChartsChanged: scheduleRebuild()
    onRangeSecondsChanged: scheduleRebuild()
    onGpuIdsChanged: syncGpus(gpuIds)
    Component.onCompleted: {
        _ready = true;
        syncGpus(gpuIds);
        scheduleRebuild();
    }
    Component.onDestruction: syncGpus([])

    // Paused rows are kept, so a host that pauses as it starts hiding doesn't go blank mid-animation.
    function scheduleRebuild() {
        if (active)
            Qt.callLater(rebuild);
    }

    // Device names only where a type shows more than one device, so a lone GPU reads "GPU".
    function rebuild() {
        const shown = active ? (metrics || []).filter(m => m.on) : [];
        rows = shown.map(m => buildRow(m, shown.some(o => o.device !== m.device && Catalog.typeOf(o.device) === Catalog.typeOf(m.device))));
    }

    // Add before remove so an id kept across a change never drops its last ref.
    function syncGpus(wanted) {
        const old = heldGpuIds;
        heldGpuIds = wanted;
        wanted.forEach(id => {
            if (old.indexOf(id) < 0)
                DgopService.addGpuPciId(id);
        });
        old.forEach(id => {
            if (wanted.indexOf(id) < 0)
                DgopService.removeGpuPciId(id);
        });
    }

    function detail(type, id, dev, vals, mount) {
        switch (type) {
        case "cpu":
            return Catalog.shortCpuName(DgopService.cpuModel);
        case "memory":
            return DgopService.totalMemoryKB > 0 ? Format.formatBytes(DgopService.usedMemoryKB * 1024, true) + " / " + Format.formatBytes(DgopService.totalMemoryKB * 1024, true) : "";
        case "gpu":
            return dev.gpu?.driver || "";
        case "disk":
            {
                if (mount) {
                    const mt = (DgopService.diskMounts ?? []).find(e => e.mount === mount);
                    return !mt ? "" : mt.used && mt.size ? mt.used + " / " + mt.size : mt.mount;
                }
                const s = vals.indexOf("space") >= 0 ? Drives.usedSpace(DriveService.drives, DgopService.diskMounts, id, "") : null;
                if (s?.used != null && s.total > 0)
                    return Drives.formatCapacity(s.used) + " / " + Drives.formatCapacity(s.total);
                return Drives.rootMostMount(dev.drive);
            }
        case "net":
            return id || NetworkService.primaryConnection || "";
        case "power":
            return SysmonService.powerStatusText();
        }
        return "";
    }

    function buildRow(m, named) {
        const type = Catalog.typeOf(m.device);
        const dev = SysmonService.device(m.device);
        const key = dev?.key ?? "";
        const gpuAsleep = !!dev && SysmonService.asleep(key);
        const powerPlugged = type === "power" && SysmonService.powerPluggedIn();
        const powerCharging = type === "power" && SysmonService.powerCharging();
        const powerDischarging = type === "power" && SysmonService.powerDischarging();
        const pluggedIdle = !!dev && powerPlugged && !powerDischarging && (m.acMode === "plugged" || !powerCharging);
        const asleep = gpuAsleep || pluggedIdle;
        const live = !!dev && !gpuAsleep;
        const idleText = pluggedIdle ? I18n.tr("Plugged in", "battery status") : "";
        const idleIcon = pluggedIdle ? "power" : "";
        const idleMuted = !pluggedIdle;
        const icon = dev?.icon ?? SysmonService.valueIcon(type, "");
        const rangeMs = rangeSeconds * 1000;
        const series = {};
        const hist = id => series[id] || (series[id] = live ? DgopService.history(key, id, rangeMs, 60) : []);
        const pair = type === "disk" ? ["read", "write"] : ["down", "up"];
        let peak = 0;
        let powerPeak = 0;
        const ratePeak = () => peak || (peak = Devices.rateAxisMax(hist(pair[0]), hist(pair[1]), 65536));
        const scale = kind => {
            switch (kind) {
            case "pct":
            case "temp":
                return 100;
            case "clock":
                return DgopService.cpuInfo?.maxFrequency > 0 ? DgopService.cpuInfo.maxFrequency : 0;
            case "power":
                return type === "power" ? (powerPeak || (powerPeak = Devices.rateAxisMax(hist("power"), [], 45))) : (dev?.gpu?.powerLimit > 0 ? dev.gpu.powerLimit : 0);
            case "rate":
                return ratePeak();
            }
            return 0;
        };
        const maximum = (kind, values) => scale(kind) || Devices.rateAxisMax(values, [], 1);

        const mount = m.mount ?? "";
        const values = m.vals.map(id => {
            const kind = Catalog.valueDef(type, id).kind;
            const value = live ? SysmonService.read(key, id, mount) : null;
            const max = scale(kind);
            // Space history is recorded per device, not per mount, so a mount gets no trend.
            const history = charts === "all" && !(mount && id === "space") ? hist(id) : [];
            const rawText = Catalog.formatValue(kind, value);
            const rawShort = Catalog.formatValue(kind, value, {
                short: true
            });
            const signed = type === "power" && powerCharging && !pluggedIdle && value !== null ? 1 : 0;
            return {
                id: id,
                label: SysmonService.valueLabel(type, id),
                icon: id === "usage" || id === "used" || id === "space" ? icon : SysmonService.valueIcon(type, id),
                kind: kind,
                value: value,
                signed: signed,
                text: signed > 0 ? "+" + rawText : rawText,
                shortText: signed > 0 ? "+" + rawShort : rawShort,
                fraction: value !== null && max > 0 ? Math.max(0, Math.min(1, value / max)) : 0,
                level: Catalog.level(type, id, value),
                history: history,
                maximum: maximum(kind, history)
            };
        });

        const main = values[0];
        const trend = {
            values: [],
            secondaryValues: [],
            maximum: 100
        };
        if (charts !== "none" && m.graph && live) {
            if (main.kind === "rate") {
                trend.values = hist(pair[0]);
                trend.secondaryValues = hist(pair[1]);
                trend.maximum = ratePeak();
            } else if (!(mount && main.id === "space")) {
                trend.values = hist(main.id);
                trend.maximum = maximum(main.kind, trend.values);
            }
        }

        const rawDetail = dev ? detail(type, SysmonService.parseKey(key).id, dev, m.vals, mount) : "";
        return {
            metric: m,
            key: key,
            type: type,
            name: named ? SysmonService.displayName(m.device) : SysmonService.typeName(type),
            icon: icon,
            detail: pluggedIdle && rawDetail === idleText ? "" : rawDetail,
            asleep: asleep,
            idleText: idleText,
            idleIcon: idleIcon,
            idleMuted: idleMuted,
            missing: !dev,
            graph: m.graph,
            values: values,
            trend: trend
        };
    }
}
