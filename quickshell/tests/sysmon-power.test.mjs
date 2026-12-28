import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const catalog = loadScript(new URL("../Services/SysmonCatalog.js", import.meta.url));
const dgopSource = readFileSync(new URL("../Services/DgopService.qml", import.meta.url), "utf8");
const sysmonSource = readFileSync(new URL("../Services/SysmonSource.qml", import.meta.url), "utf8");
const sysmonServiceSource = readFileSync(new URL("../Services/SysmonService.qml", import.meta.url), "utf8");
const plain = (value) => JSON.parse(JSON.stringify(value));

function evalSysmonSourcePower(state) {
    const dgopModulesMatch = sysmonSource.match(/^\s*readonly property var dgopModules:\s*(.+)$/m);
    const powerFallbackMatch = sysmonSource.match(/^\s*readonly property bool powerFallback:\s*(.+)$/m);
    assert.ok(dgopModulesMatch, "dgopModules binding not found");
    assert.ok(powerFallbackMatch, "powerFallback binding not found");
    const hasPower = state.modules.indexOf("power") >= 0;
    const context = vm.createContext({
        root: { modules: state.modules },
        hasPower,
        DgopService: {
            isModuleAvailable: (m) => m === "power" && state.dgopAvailable
        },
        BatteryService: {
            usePreferred: state.usePreferred,
            batteryAvailable: state.batteryAvailable
        }
    });
    return {
        dgopModules: plain(vm.runInContext(dgopModulesMatch[1], context)),
        powerFallback: Boolean(vm.runInContext(powerFallbackMatch[1], context))
    };
}

function createSysmonServiceHarness(dgop, battery) {
    const context = vm.createContext({
        hasPower: (dgop.availableModules ?? []).includes("power") || dgop.powerAvailable || battery.batteryAvailable,
        I18n: { tr: (s) => s },
        DgopService: dgop,
        BatteryService: battery,
        parseKey: (key) => (key === "power" ? { type: "power", id: "" } : { type: "", id: key })
    });
    const methods = ["powerPluggedIn", "powerFallbackWatts", "powerCharging", "powerDischarging", "powerStatusText", "read"];
    const found = [];
    for (const match of sysmonServiceSource.matchAll(/^    function (\w+)\([^\n]*\)(?:: \w+)? \{\n[\s\S]*?^    \}/gm)) {
        if (!methods.includes(match[1]))
            continue;
        found.push(match[1]);
        vm.runInContext(match[0], context);
    }
    assert.deepEqual(found.sort(), [...methods].sort());
    return context;
}

function createDgopHarness() {
    let recordedSamples = [];
    const requests = [];
    const deferred = [];
    const context = vm.createContext({
        availableModules: [],
        refCount: 0,
        enabledModules: [],
        pollingActive: false,
        dgopAvailable: true,
        subscriptionGeneration: 0,
        _powerRefreshPending: false,
        _powerRefreshFailed: [],
        _powerRequestSeq: 0,
        _lastAppliedPowerSeq: 0,
        historyStore: null,
        historyRetentionMs: 1800000,
        historyRevision: 0,
        powerAvailable: false,
        powerWatts: null,
        powerState: "",
        powerAcOnline: null,
        Qt: {
            callLater: (fn) => deferred.push(fn)
        },
        request: (method, params, cb) => requests.push({ method, params, cb }),
        SysmonHistory: {
            key: (device, value) => device + "/" + value,
            create: () => ({}),
            dropDevices: () => false,
            record: (_store, _time, samples) => {
                recordedSamples = samples;
                return true;
            },
            prune: () => false
        },
        getRecordedSamples: () => recordedSamples,
        getRequests: () => requests,
        flushDeferred: () => {
            while (deferred.length > 0)
                deferred.shift()();
        },
        statsUpdated() {}
    });
    const methods = ["isModuleAvailable", "hasModule", "wantsUsage", "refreshPower", "parseData", "releaseUnusedData", "recordHistory"];
    const found = [];
    for (const match of dgopSource.matchAll(/^    function (\w+)\([^\n]*\)(?:: \w+)? \{\n[\s\S]*?^    \}/gm)) {
        if (!methods.includes(match[1]))
            continue;
        found.push(match[1]);
        vm.runInContext(match[0], context);
    }
    assert.deepEqual(found.sort(), [...methods].sort());
    return context;
}

test("power is a bare sysmon device key", () => {
    assert.equal(catalog.typeOf("power"), "power");
    assert.equal(catalog.typeOf("power:0"), "");
    assert.deepEqual(plain(catalog.modulesFor([{ device: "power", vals: ["power"], on: true }])), ["power"]);
    assert.deepEqual(
        plain(catalog.modulesFor([
            { device: "cpu", vals: ["usage"], on: true },
            { device: "memory", vals: ["used"], on: true },
            { device: "power", vals: ["power"], on: true }
        ])),
        ["cpu-usage", "memory-usage", "power"]
    );
});

test("formatValue formats watts with one decimal under 10W unless short", () => {
    assert.equal(catalog.formatValue("power", 0), "0 W");
    assert.equal(catalog.formatValue("power", 6.42), "6.4 W");
    assert.equal(catalog.formatValue("power", 6.42, { short: true }), "6 W");
    assert.equal(catalog.formatValue("power", 9.96), "10 W");
    assert.equal(catalog.formatValue("power", Number.NaN), "—");
    assert.equal(catalog.formatValue("power", Number.POSITIVE_INFINITY), "—");
});

test("normalizeMetrics keeps valid power acMode options and drops defaults", () => {
    const out = plain(catalog.normalizeMetrics([
        { device: "power", vals: ["power"], acMode: "charge" },
        { device: "power", vals: ["power"], acMode: "plugged" },
        { device: "power", vals: ["power"], acMode: "hide" },
        { device: "power", vals: ["power"], acMode: "bogus" },
        { device: "cpu", vals: ["usage"], acMode: "hide" }
    ]));
    assert.deepEqual(out.map(m => m.acMode), [undefined, "plugged", "hide", undefined, undefined]);
});

test("DgopService gates power availability, ingestion, and release on module refs", () => {
    const ctx = createDgopHarness();
    assert.equal(ctx.isModuleAvailable("power"), false);
    ctx.availableModules = ["cpu", "memory"];
    assert.equal(ctx.isModuleAvailable("power"), false);
    ctx.availableModules = ["cpu", "power"];
    assert.equal(ctx.isModuleAvailable("power"), true);

    const payload = { power: { available: true, acOnline: false, state: "discharging", watts: 14.34 } };
    ctx.parseData(payload);
    assert.equal(ctx.powerAvailable, false);
    assert.equal(ctx.powerWatts, null);
    assert.equal(ctx.powerState, "");
    assert.equal(ctx.powerAcOnline, null);
    assert.deepEqual(plain(ctx.getRecordedSamples()), []);

    ctx.refCount = 1;
    ctx.enabledModules = ["power"];
    ctx.pollingActive = true;
    ctx.parseData(payload);
    assert.equal(ctx.powerAvailable, true);
    assert.equal(ctx.powerWatts, 14.3);
    assert.equal(ctx.powerState, "discharging");
    assert.equal(ctx.powerAcOnline, false);
    assert.deepEqual(plain(ctx.getRecordedSamples()), [["power/power", 14.3]]);

    ctx.parseData({ power: { available: true, state: "discharging" } });
    assert.equal(ctx.powerAvailable, true);
    assert.equal(ctx.powerWatts, null);
    assert.equal(ctx.powerState, "discharging");
    assert.equal(ctx.powerAcOnline, null);
    assert.deepEqual(plain(ctx.getRecordedSamples()), []);

    ctx.parseData({ power: { available: false, watts: 12, acOnline: true, state: "charging" } });
    assert.equal(ctx.powerAvailable, false);
    assert.equal(ctx.powerWatts, null);
    assert.equal(ctx.powerState, "");
    assert.equal(ctx.powerAcOnline, null);
    assert.deepEqual(plain(ctx.getRecordedSamples()), []);

    ctx.refCount = 0;
    ctx.enabledModules = [];
    ctx.pollingActive = false;
    ctx.releaseUnusedData();
    assert.equal(ctx.powerAvailable, false);
    assert.equal(ctx.powerWatts, null);
    assert.equal(ctx.powerState, "");
    assert.equal(ctx.powerAcOnline, null);
});

test("DgopService refreshPower coalesces calls and drops stale replies", () => {
    const ctx = createDgopHarness();
    ctx.availableModules = ["power"];
    ctx.refCount = 1;
    ctx.enabledModules = ["power"];
    ctx.pollingActive = true;

    ctx.refreshPower();
    ctx.refreshPower();
    ctx.flushDeferred();
    assert.equal(ctx.getRequests().length, 1);
    const req1 = ctx.getRequests()[0];

    ctx.refreshPower();
    ctx.flushDeferred();
    assert.equal(ctx.getRequests().length, 2);
    const req2 = ctx.getRequests()[1];

    req2.cb({ result: { power: { available: true, acOnline: false, state: "discharging", watts: 18.2 } } });
    req1.cb({ result: { power: { available: true, acOnline: true, state: "full", watts: 0 } } });
    assert.equal(ctx.powerAcOnline, false);
    assert.equal(ctx.powerState, "discharging");
    assert.equal(ctx.powerWatts, 18.2);

    ctx.refreshPower();
    ctx.flushDeferred();
    const req3 = ctx.getRequests()[2];
    ctx.enabledModules = [];
    ctx.releaseUnusedData();
    ctx.subscriptionGeneration++;
    ctx.enabledModules = ["power"];
    ctx.subscriptionGeneration++;
    req3.cb({ result: { power: { available: true, acOnline: true, state: "charging", watts: 30 } } });
    assert.equal(ctx.powerAvailable, false);
    assert.equal(ctx.powerWatts, null);

    let failA = 0;
    let failB = 0;
    ctx.refreshPower(() => failA++);
    ctx.refreshPower(() => failB++);
    ctx.flushDeferred();
    const req4 = ctx.getRequests()[3];
    req4.cb({ error: "failed" });
    assert.equal(failA, 1);
    assert.equal(failB, 1);

    let failEarly = 0;
    ctx.dgopAvailable = false;
    ctx.refreshPower(() => failEarly++);
    assert.equal(failEarly, 1);
});

test("SysmonSource routes power polling to BatteryService when usePreferred is enabled", () => {
    assert.deepEqual(
        evalSysmonSourcePower({ modules: ["power"], dgopAvailable: true, batteryAvailable: true, usePreferred: true }),
        { dgopModules: [], powerFallback: true }
    );
    assert.deepEqual(
        evalSysmonSourcePower({ modules: ["power"], dgopAvailable: true, batteryAvailable: true, usePreferred: false }),
        { dgopModules: ["power"], powerFallback: false }
    );
    assert.deepEqual(
        evalSysmonSourcePower({ modules: ["power"], dgopAvailable: false, batteryAvailable: true, usePreferred: false }),
        { dgopModules: [], powerFallback: true }
    );
});

test("SysmonService applies deadband to BatteryService fallback when powerWatts is null", () => {
    const chargingIdle = createSysmonServiceHarness(
        { powerAvailable: true, powerAcOnline: true, powerState: "charging", powerWatts: null },
        { usePreferred: false, batteryAvailable: true, isPluggedIn: true, isCharging: true, signedChangeRate: 0 }
    );
    assert.equal(chargingIdle.powerPluggedIn(), true);
    assert.equal(chargingIdle.powerCharging(), false);
    assert.equal(chargingIdle.read("power", "power"), 0);

    const chargingActive = createSysmonServiceHarness(
        { powerAvailable: true, powerAcOnline: true, powerState: "charging", powerWatts: null },
        { usePreferred: false, batteryAvailable: true, isPluggedIn: true, isCharging: true, signedChangeRate: 12.4 }
    );
    assert.equal(chargingActive.powerCharging(), true);
    assert.equal(chargingActive.read("power", "power"), 12.4);

    const dischargingIdle = createSysmonServiceHarness(
        { powerAvailable: true, powerAcOnline: false, powerState: "discharging", powerWatts: null },
        { usePreferred: false, batteryAvailable: true, isPluggedIn: false, isCharging: false, signedChangeRate: 0 }
    );
    assert.equal(dischargingIdle.powerDischarging(), false);

    const dischargingActive = createSysmonServiceHarness(
        { powerAvailable: true, powerAcOnline: false, powerState: "discharging", powerWatts: null },
        { usePreferred: false, batteryAvailable: true, isPluggedIn: false, isCharging: false, signedChangeRate: -12.4 }
    );
    assert.equal(dischargingActive.powerDischarging(), true);

    const noBatteryFallback = createSysmonServiceHarness(
        { powerAvailable: true, powerAcOnline: true, powerState: "charging", powerWatts: null },
        { usePreferred: false, batteryAvailable: false, isPluggedIn: false, isCharging: false, signedChangeRate: 0 }
    );
    assert.equal(noBatteryFallback.powerCharging(), true);
    assert.equal(noBatteryFallback.read("power", "power"), null);

    const laggingDischarging = createSysmonServiceHarness(
        { powerAvailable: true, powerAcOnline: true, powerState: "charging", powerWatts: null },
        { usePreferred: false, batteryAvailable: true, isPluggedIn: false, isCharging: false, signedChangeRate: -12.4 }
    );
    assert.equal(laggingDischarging.read("power", "power"), null);
    assert.equal(laggingDischarging.powerCharging(), true);

    const laggingCharging = createSysmonServiceHarness(
        { powerAvailable: true, powerAcOnline: false, powerState: "discharging", powerWatts: null },
        { usePreferred: false, batteryAvailable: true, isPluggedIn: true, isCharging: true, signedChangeRate: 12.4 }
    );
    assert.equal(laggingCharging.read("power", "power"), null);
    assert.equal(laggingCharging.powerDischarging(), true);

    const dischargingPluggedDeadband = createSysmonServiceHarness(
        { powerAvailable: true, powerAcOnline: true, powerState: "discharging", powerWatts: null },
        { usePreferred: false, batteryAvailable: true, isPluggedIn: true, isCharging: false, signedChangeRate: 0 }
    );
    assert.equal(dischargingPluggedDeadband.powerStatusText(), "Plugged in");
});

test("SysmonSource handlePowerTransition refreshes dgop or rebuilds fallback", () => {
    const match = sysmonSource.match(/^    function handlePowerTransition\(\) \{\n[\s\S]*?^    \}/m);
    assert.ok(match, "handlePowerTransition not found");

    const run = (state) => {
        let rebuilds = 0;
        let refreshCalls = 0;
        let lastOnFailed = null;
        const context = vm.createContext({
            _ready: state._ready,
            active: state.active,
            hasPower: state.hasPower,
            DgopService: {
                isModuleAvailable: (m) => m === "power" && state.dgopModuleAvailable,
                refreshPower: (onFailed) => {
                    refreshCalls++;
                    lastOnFailed = onFailed;
                }
            },
            BatteryService: { usePreferred: state.usePreferred },
            scheduleRebuild: () => rebuilds++
        });
        vm.runInContext(match[0], context);
        context.handlePowerTransition();
        return {
            get rebuilds() {
                return rebuilds;
            },
            refreshCalls,
            triggerFailure: () => lastOnFailed && lastOnFailed()
        };
    };

    const dgopPath = run({ _ready: true, active: true, hasPower: true, dgopModuleAvailable: true, usePreferred: false });
    assert.equal(dgopPath.refreshCalls, 1);
    assert.equal(dgopPath.rebuilds, 0);
    dgopPath.triggerFailure();
    assert.equal(dgopPath.rebuilds, 1);

    const preferredPath = run({ _ready: true, active: true, hasPower: true, dgopModuleAvailable: true, usePreferred: true });
    assert.equal(preferredPath.refreshCalls, 0);
    assert.equal(preferredPath.rebuilds, 1);
});
