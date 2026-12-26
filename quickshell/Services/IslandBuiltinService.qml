pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.Common
import qs.Services
import "../Common/IslandGoodies.js" as Goodies

Singleton {
    id: root

    readonly property var log: Log.scoped("IslandBuiltinService")

    property int refCount: 0
    property var _hostFeatures: ({})

    readonly property bool recordingWanted: root.refCount > 0 && Object.keys(root._hostFeatures).some(key => root._hostFeatures[key]?.recording === true)
    readonly property bool usbWanted: root.refCount > 0 && Object.keys(root._hostFeatures).some(key => root._hostFeatures[key]?.usb === true)

    property real _recordingStartedAtMs: 0
    property bool _recordingDismissed: false
    readonly property bool screensharingActive: root.recordingWanted && PrivacyService.screensharingActive
    readonly property bool recordingWingActive: root.screensharingActive && !root._recordingDismissed

    property var _timers: []
    property int _nextTimerSeq: 1

    readonly property string udisksService: "org.freedesktop.UDisks2"
    readonly property string udisksPath: "/org/freedesktop/UDisks2"
    readonly property string objectManagerIface: "org.freedesktop.DBus.ObjectManager"
    readonly property string propertiesIface: "org.freedesktop.DBus.Properties"
    readonly property string filesystemIface: "org.freedesktop.UDisks2.Filesystem"
    readonly property string blockIface: "org.freedesktop.UDisks2.Block"
    readonly property bool usbMonitoringWanted: root.usbWanted && DMSService.isConnected && DMSService.capabilities.includes("dbus")
    property bool _udisksSubscribed: false
    property var _udisksSubscriptionIds: []
    property var _knownMounts: null

    function setHostFeatures(hostKey, recordingEnabled, usbEnabled) {
        if (!hostKey)
            return;
        const nextRecording = recordingEnabled === true;
        const nextUsb = usbEnabled === true;
        const existing = root._hostFeatures[hostKey];
        if (existing && existing.recording === nextRecording && existing.usb === nextUsb)
            return;
        const next = Object.assign({}, root._hostFeatures);
        next[hostKey] = {
            recording: nextRecording,
            usb: nextUsb
        };
        root._hostFeatures = next;
    }

    function clearHostFeatures(hostKey) {
        if (!hostKey || !root._hostFeatures[hostKey])
            return;
        const next = Object.assign({}, root._hostFeatures);
        delete next[hostKey];
        root._hostFeatures = next;
    }

    onScreensharingActiveChanged: {
        if (root.screensharingActive) {
            root._recordingDismissed = false;
            root._recordingStartedAtMs = Date.now();
            root.publishRecording(true);
        } else {
            root._recordingDismissed = false;
            root._recordingStartedAtMs = 0;
            IslandActivityService.remove("recording", "screencast");
        }
    }

    function publishRecording(announce) {
        if (!root.recordingWingActive)
            return;
        const elapsed = Math.max(0, Math.floor((Date.now() - root._recordingStartedAtMs) / 1000));
        IslandActivityService.publish("recording", "screencast", Goodies.recordingPayload(elapsed, announce === true, I18n.tr("Record", "island recording wing compact prefix"), I18n.tr("Stop", "island activity action stopping recording")));
    }

    function _timerLabels() {
        return {
            fallbackTitle: I18n.tr("Duration", "island timer fallback title"),
            completedText: I18n.tr("Completed", "island timer finished subtitle"),
            addMinuteText: "+1m",
            stopText: I18n.tr("Stop", "island timer stop action"),
            dismissText: I18n.tr("Dismiss", "island timer dismiss action")
        };
    }

    function startTimer(rawSeconds, rawLabel) {
        const secs = Math.min(86400, Math.floor(Number(rawSeconds)));
        if (!Number.isFinite(secs) || secs <= 0)
            return "INVALID_DURATION";
        const id = "t" + (root._nextTimerSeq++);
        const label = String(rawLabel || "").trim();
        const now = Date.now();
        const entry = {
            id: id,
            label: label,
            totalSeconds: secs,
            endsAtMs: now + secs * 1000
        };
        root._timers = root._timers.concat([entry]);
        IslandActivityService.publish("timer", id, Goodies.timerPayload({
            id: id,
            label: label,
            totalSeconds: secs,
            remainingSeconds: secs,
            completed: false
        }, true, root._timerLabels()));
        return "TIMER_STARTED:" + id;
    }

    function addTimerSeconds(rawSeconds, targetId) {
        const delta = Math.floor(Number(rawSeconds));
        if (!Number.isFinite(delta) || delta === 0)
            return "INVALID_DURATION";
        const target = targetId ? root._timers.find(t => t.id === targetId) : root._timers[root._timers.length - 1];
        if (!target)
            return "TIMER_NOT_FOUND";
        const now = Date.now();
        const currentRem = Math.max(0, Math.ceil((target.endsAtMs - now) / 1000));
        const nextRem = Math.min(86400, currentRem + delta);
        if (nextRem <= 0)
            return root.cancelTimer(target.id);
        const nextTotal = Math.max(nextRem, target.totalSeconds + (delta > 0 ? delta : 0));
        const nextEntry = {
            id: target.id,
            label: target.label,
            totalSeconds: nextTotal,
            endsAtMs: now + nextRem * 1000
        };
        root._timers = root._timers.map(t => t.id === target.id ? nextEntry : t);
        IslandActivityService.publish("timer", target.id, Goodies.timerPayload({
            id: target.id,
            label: target.label,
            totalSeconds: nextTotal,
            remainingSeconds: nextRem,
            completed: false
        }, false, root._timerLabels()));
        return "TIMER_UPDATED:" + target.id;
    }

    function cancelTimer(targetId) {
        const target = targetId ? root._timers.find(t => t.id === targetId) : root._timers[root._timers.length - 1];
        if (!target)
            return "TIMER_NOT_FOUND";
        root._timers = root._timers.filter(t => t.id !== target.id);
        IslandActivityService.remove("timer", target.id);
        return "TIMER_CANCELED:" + target.id;
    }

    function clearTimers() {
        const existing = root._timers.slice();
        root._timers = [];
        for (const t of existing)
            IslandActivityService.remove("timer", t.id);
        return "TIMERS_CLEARED";
    }

    function tickTimers() {
        const now = Date.now();
        const survivors = [];
        const completed = [];
        const labels = root._timerLabels();
        for (const t of root._timers) {
            const rem = Math.ceil((t.endsAtMs - now) / 1000);
            if (rem <= 0) {
                completed.push(t);
            } else {
                survivors.push(t);
                IslandActivityService.publish("timer", t.id, Goodies.timerPayload({
                    id: t.id,
                    label: t.label,
                    totalSeconds: t.totalSeconds,
                    remainingSeconds: rem,
                    completed: false
                }, false, labels));
            }
        }
        if (completed.length > 0) {
            root._timers = survivors;
            for (const done of completed) {
                // Remove the persistent entry first so IslandActivityService registers completion cleanly.
                IslandActivityService.remove("timer", done.id);
                IslandActivityService.publish("timer", done.id, Goodies.timerPayload({
                    id: done.id,
                    label: done.label,
                    totalSeconds: done.totalSeconds,
                    remainingSeconds: 0,
                    completed: true
                }, true, labels));
            }
        }
    }

    onUsbMonitoringWantedChanged: {
        if (root.usbMonitoringWanted)
            root.subscribeUdisks();
        else
            root.unsubscribeUdisks();
    }

    function _rememberUdisksSubscription(response) {
        const id = response?.result?.subscriptionId;
        if (response?.error || !id)
            return;
        if (!root._udisksSubscribed) {
            if (DMSService.isConnected)
                DMSService.dbusUnsubscribe(id, null);
            return;
        }
        root._udisksSubscriptionIds = root._udisksSubscriptionIds.concat([id]);
    }

    function subscribeUdisks() {
        if (!root.usbMonitoringWanted || root._udisksSubscribed)
            return;
        root._udisksSubscribed = true;
        root._knownMounts = null;
        DMSService.dbusSubscribe("system", root.udisksService, "", root.objectManagerIface, "InterfacesAdded", root._rememberUdisksSubscription);
        DMSService.dbusSubscribe("system", root.udisksService, "", root.objectManagerIface, "InterfacesRemoved", root._rememberUdisksSubscription);
        DMSService.dbusSubscribe("system", root.udisksService, "", root.propertiesIface, "PropertiesChanged", root._rememberUdisksSubscription);
        root.usbRefreshAction.schedule();
    }

    function unsubscribeUdisks() {
        if (!root._udisksSubscribed)
            return;
        root._udisksSubscribed = false;
        root._knownMounts = null;
        const ids = root._udisksSubscriptionIds;
        root._udisksSubscriptionIds = [];
        if (DMSService.isConnected)
            ids.forEach(id => DMSService.dbusUnsubscribe(id, null));
        IslandActivityService.clearSource("drive");
    }

    function refreshRemovableMounts() {
        if (!root._udisksSubscribed || !root.usbMonitoringWanted)
            return;
        DMSService.dbusCall("system", root.udisksService, root.udisksPath, root.objectManagerIface, "GetManagedObjects", [], response => {
            if (!root._udisksSubscribed || response?.error || !response?.result)
                return;
            const rawObjects = response.result?.values ? response.result.values[0] : response.result;
            const mounts = Goodies.extractRemovableMounts(rawObjects);
            const prevMounts = root._knownMounts || {};
            const diff = Goodies.diffRemovableMounts(root._knownMounts, mounts);
            root._knownMounts = diff.nextMap;
            for (const removedPath of diff.removed) {
                const removedId = prevMounts[removedPath]?.activityId || Goodies.driveActivityId(removedPath);
                IslandActivityService.remove("drive", removedId);
            }
            for (const addedMount of diff.added) {
                IslandActivityService.publish("drive", addedMount.activityId, {
                    category: "hardware",
                    position: "right",
                    persistent: false,
                    announce: true,
                    compact: "label",
                    icon: "usb",
                    title: addedMount.label,
                    subtitle: I18n.tr("Connected", "island removable drive connected subtitle"),
                    status: addedMount.mountPoint,
                    actions: [
                        {
                            id: "open",
                            label: I18n.tr("Open", "island removable drive open in file manager action"),
                            role: "primary"
                        },
                        {
                            id: "unmount",
                            label: I18n.tr("Disconnect", "island removable drive unmount action")
                        }
                    ]
                });
            }
        });
    }

    function _findMountForActivityId(id) {
        if (!root._knownMounts || !id)
            return null;
        if (root._knownMounts[id])
            return root._knownMounts[id];
        const paths = Object.keys(root._knownMounts);
        for (let i = 0; i < paths.length; i++) {
            const mount = root._knownMounts[paths[i]];
            if (mount && mount.activityId === id)
                return mount;
        }
        return null;
    }

    function handleActivityAction(source, id, action) {
        if (source === "recording" && id === "screencast" && action === "stop") {
            root._recordingDismissed = true;
            IslandActivityService.remove("recording", "screencast");
            return;
        }
        if (source === "timer") {
            if (action === "add60")
                root.addTimerSeconds(60, id);
            else if (action === "cancel")
                root.cancelTimer(id);
            else if (action === "dismiss")
                IslandActivityService.remove("timer", id);
            return;
        }
        if (source === "drive") {
            const mount = root._findMountForActivityId(id);
            if (action === "open") {
                const url = mount?.mountPoint ? Goodies.fileUrlForPath(mount.mountPoint) : "";
                if (url)
                    Qt.openUrlExternally(url);
                IslandActivityService.remove("drive", mount?.activityId || id);
            } else if (action === "unmount") {
                if (!mount || String(mount.path || "").indexOf("/org/freedesktop/UDisks2/") !== 0)
                    return;
                DMSService.dbusCall("system", root.udisksService, mount.path, root.filesystemIface, "Unmount", [{}], response => {
                    if (response?.error)
                        root.log.warn("Unmount failed for", mount.path, response.error);
                    else
                        IslandActivityService.remove("drive", mount.activityId);
                });
            }
        }
    }

    property Ref privacyRef: Ref {
        service: PrivacyService
        active: root.recordingWanted
    }

    property Timer recordingTimer: Timer {
        interval: 1000
        repeat: true
        running: root.recordingWingActive
        onTriggered: root.publishRecording(false)
    }

    property Timer countdownTimer: Timer {
        interval: 1000
        repeat: true
        running: root._timers.length > 0 && (root.refCount > 0 || IslandActivityService.islandAvailable)
        onTriggered: root.tickTimers()
    }

    property DeferredAction usbRefreshAction: DeferredAction {
        onTriggered: root.refreshRemovableMounts()
    }

    property Connections dmsConnection: Connections {
        target: DMSService
        enabled: root._udisksSubscribed
        function onDbusSignalReceived(subscriptionId, data) {
            const matchedSub = root._udisksSubscriptionIds.indexOf(subscriptionId) >= 0;
            const matchedPath = data?.path?.indexOf("/org/freedesktop/UDisks2/") === 0;
            if (!matchedSub && !matchedPath)
                return;
            if (data?.member === "PropertiesChanged" && data.body?.[0] !== root.filesystemIface && data.body?.[0] !== root.blockIface)
                return;
            root.usbRefreshAction.schedule();
        }
    }

    property Connections actionConnection: Connections {
        target: IslandActivityService
        function onActionInvoked(source, id, action) {
            root.handleActivityAction(source, id, action);
        }
    }

    property IpcHandler timerIpc: IpcHandler {
        target: "islandTimer"

        function start(seconds: string): string {
            return root.startTimer(seconds, "");
        }

        function startNamed(seconds: string, label: string): string {
            return root.startTimer(seconds, label);
        }

        function add(seconds: string, id: string): string {
            return root.addTimerSeconds(seconds, id);
        }

        function cancel(id: string): string {
            return root.cancelTimer(id);
        }

        function clear(): string {
            return root.clearTimers();
        }

        function status(): string {
            const now = Date.now();
            return JSON.stringify(root._timers.map(t => ({
                id: t.id,
                label: t.label,
                totalSeconds: t.totalSeconds,
                remainingSeconds: Math.max(0, Math.ceil((t.endsAtMs - now) / 1000))
            })));
        }
    }
}
