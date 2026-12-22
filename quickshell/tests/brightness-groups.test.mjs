import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import vm from "node:vm";
import { loadScript } from "./qml-script.mjs";

const SERVICE = "../Services/BrightnessService.qml";
const plain = value => JSON.parse(JSON.stringify(value));

function functionSource(file, name) {
    const source = readFileSync(new URL(file, import.meta.url), "utf8");
    const found = source.match(new RegExp(`^    function ${name}\\([^)]*\\) \\{\\n[\\s\\S]*?^    \\}`, "m"));
    if (!found)
        throw new Error(`${name} not found in ${file}`);
    return found[0];
}

function service(globals) {
    const context = vm.createContext({
        QmlUtils: loadScript(new URL("../Common/QmlUtils.js", import.meta.url)),
        I18n: { tr: text => text },
        Quickshell: { screens: [] },
        CompositorService: { getFocusedScreen: () => null },
        SettingsData: { getScreenDisplayName: screen => screen?.name ?? "" },
        SessionData: {
            lastBrightnessDevice: "",
            getBrightnessExponential: () => false,
            getBrightnessExponent: () => 2.0,
            setBrightnessExponential() {},
            setBrightnessUserSetValue() {},
            clearBrightnessUserSetValue() {},
            setLastBrightnessDevice() {}
        },
        DMSService: {
            isConnected: true,
            sendRequest() {}
        },
        ToastService: {
            showError() {},
            dismissCategory() {}
        },
        log: {
            warn() {},
            error() {}
        },
        CacheData: { brightnessDevicePins: {} },
        devices: [],
        deviceBrightness: {},
        deviceBrightnessUserSet: {},
        deviceMaxCache: {},
        userControlledDevices: {},
        pendingOsdDevices: {},
        pendingRequestSeq: {},
        brightnessVersion: 0,
        brightnessInitialized: true,
        brightnessAvailable: true,
        suppressOsd: false,
        currentDevice: "",
        lastIpcGroup: [],
        lastIpcDevice: "",
        linearToExponential: value => value,
        deviceSwitched() {},
        brightnessChanged() {}
    });
    context.root = context;
    for (const name of [
        "markDeviceUserControlled",
        "isDeviceUserControlled",
        "clearDeviceUserControlled",
        "markDevicePendingOsd",
        "clearDevicePendingOsd",
        "deviceMinFloor",
        "isDiscreteDevice",
        "isExponentialForDevice",
        "usesRawScale",
        "resolveDisplayMax",
        "normalizeDevice",
        "stateValueForDevice",
        "updateSingleDevice",
        "updateFromBrightnessState",
        "setBrightness",
        "getDeviceBrightness",
        "getCurrentDeviceInfo",
        "getCurrentDeviceInfoByName",
        "brightnessMinimum",
        "brightnessMaximum",
        "brightnessUnit",
        "effectiveStep",
        "getDevicePercent",
        "setCurrentDevice",
        "internalPanelActive",
        "isInternalPanelName",
        "internalPanelDevice",
        "getDefaultDevice",
        "setGroupBrightness",
        "lastIpcTargets",
        "resolveScreen",
        "pinnedDevices",
        "screenPinnedDevices",
        "screenMatchedDevice",
        "screenAutoTargets",
        "screenBrightnessTargets",
        "sliderDefaultTargets",
        "getPreferredDevices",
        "adjustScreenBrightness",
        "screenTargets",
        "screenShowsOsd",
        "screenLeadDevice",
        "deviceTail",
        "deviceTitle",
        "deviceClassLabel",
        "deviceDetail",
        "brightnessIconName",
        "requestBrightnessState",
        "ipcSet",
        "ipcStep",
        "ipcIncrement",
        "ipcDecrement",
        "ipcStatus",
        "ipcList",
        "ipcEnableExponential",
        "ipcDisableExponential",
        "ipcToggleExponential"
    ])
        vm.runInContext(functionSource(SERVICE, name), context);
    Object.assign(context, globals);
    return context;
}

function recordingService(ranges) {
    const calls = [];
    const context = service({
        getCurrentDeviceInfoByName: id => ranges[id],
        brightnessMinimum: info => info?.min ?? 1,
        brightnessMaximum: info => info?.max ?? 100,
        setBrightness(value, id, suppressOsd) {
            calls.push([value, id, suppressOsd]);
            context.lastIpcDevice = id;
            context.lastIpcGroup = [];
        }
    });
    return { context, calls };
}

test("a group maps the lead's position onto each member's range and sets the lead last", () => {
    const { context, calls } = recordingService({
        "backlight:a": { min: 1, max: 100 },
        "ddc:i2c-11": { min: 1, max: 100 },
        "ddc:i2c-12": { min: 0, max: 50 }
    });

    context.setGroupBrightness(51, ["ddc:i2c-11", "backlight:a", "ddc:i2c-12"], false);

    assert.deepEqual(calls, [[51, "backlight:a", true], [25, "ddc:i2c-12", true], [51, "ddc:i2c-11", false]]);
    assert.deepEqual(plain(context.lastIpcTargets()), ["ddc:i2c-11", "backlight:a", "ddc:i2c-12"]);
});

test("a single or default target is set once and never becomes a group", () => {
    const { context, calls } = recordingService({});

    context.setGroupBrightness(40, [""], false);

    assert.deepEqual(calls, [[40, "", false]]);
    assert.deepEqual(plain(context.lastIpcTargets()), [""]);
});

test("follow-up controls drop the group once another device became the last target", () => {
    const context = service({ lastIpcGroup: ["ddc:i2c-11", "ddc:i2c-12"], lastIpcDevice: "backlight:a" });

    assert.deepEqual(plain(context.lastIpcTargets()), ["backlight:a"]);
});

test("pins read legacy single-device strings and skip unplugged devices", () => {
    const devices = [{ id: "backlight:a" }, { id: "ddc:i2c-11" }];
    const context = service({
        devices,
        CacheData: { brightnessDevicePins: { "eDP-1": "backlight:a", "DP-1": ["ddc:i2c-12", "ddc:i2c-11", "backlight:a"] } }
    });

    assert.deepEqual(plain(context.pinnedDevices("eDP-1")), ["backlight:a"]);
    assert.deepEqual(plain(context.pinnedDevices("DP-1")), ["ddc:i2c-11", "backlight:a"]);
    assert.deepEqual(plain(context.pinnedDevices("")), []);
});

test("each screen targets its own pins and only unpinned screens follow the last target", () => {
    const context = service({
        devices: [{ id: "ddc:i2c-11" }, { id: "ddc:i2c-12" }, { id: "ddc:i2c-13" }, { id: "backlight:a" }],
        SettingsData: { getScreenDisplayName: screen => screen.name },
        CacheData: { brightnessDevicePins: { "DP-1": ["ddc:i2c-11"], "DP-2": ["ddc:i2c-12", "ddc:i2c-13"] } },
        lastIpcDevice: "backlight:a"
    });

    assert.deepEqual(plain(context.screenTargets({ name: "DP-1" })), ["ddc:i2c-11"]);
    assert.equal(context.screenLeadDevice({ name: "DP-1" }), "ddc:i2c-11");
    assert.deepEqual(plain(context.screenTargets({ name: "DP-2" })), ["ddc:i2c-12", "ddc:i2c-13"]);
    assert.equal(context.screenLeadDevice({ name: "DP-2" }), "ddc:i2c-12");
    assert.deepEqual(plain(context.screenTargets({ name: "HDMI-1" })), ["backlight:a"]);
    assert.equal(context.screenLeadDevice({ name: "HDMI-1" }), "backlight:a");
    assert.deepEqual(plain(context.screenTargets(null)), ["backlight:a"]);
});

test("only screens that target the changed device react to it", () => {
    const context = service({
        devices: [{ id: "ddc:i2c-11" }, { id: "ddc:i2c-12" }, { id: "ddc:i2c-13" }],
        SettingsData: { getScreenDisplayName: screen => screen.name },
        CacheData: { brightnessDevicePins: { "DP-1": ["ddc:i2c-11"], "DP-2": ["ddc:i2c-12", "ddc:i2c-13"] } }
    });

    const changed = ["ddc:i2c-11"];
    assert.equal(context.screenShowsOsd({ name: "DP-1" }, changed), true);
    assert.equal(context.screenShowsOsd({ name: "DP-2" }, changed), false);
    assert.equal(context.screenShowsOsd({ name: "HDMI-1" }, changed), true);
    assert.equal(context.screenShowsOsd(null, changed), true);
});

test("pins silence a device that changes on its own but never the keyboard backlight", () => {
    const panel = "backlight:gmux_backlight";
    const touchBar = "backlight:appletb_backlight";
    const keyboard = "leds::white:kbd_backlight";
    const devices = [{ id: panel, class: "backlight" }, { id: touchBar, class: "backlight" }, { id: keyboard, class: "leds" }];
    const context = service({
        devices,
        SettingsData: { getScreenDisplayName: screen => screen.name },
        CacheData: { brightnessDevicePins: { "eDP-1": [panel] } },
        lastIpcDevice: panel
    });
    const screen = { name: "eDP-1" };

    assert.equal(context.screenShowsOsd(screen, [touchBar]), false);
    assert.equal(context.screenShowsOsd(screen, [panel]), true);
    assert.equal(context.screenShowsOsd(screen, [keyboard]), true);
});

test("screenBrightnessTargets resolves pins, internal panel, per-screen software, and unambiguous single external DDC", () => {
    const screens = [{ name: "eDP-1" }, { name: "DP-1" }];
    const context = service({
        Quickshell: { screens },
        devices: [
            { id: "backlight:intel_backlight", class: "backlight" },
            { id: "ddc:i2c-7", class: "ddc" },
            { id: "software:HDMI-A-1", class: "software" }
        ],
        CacheData: { brightnessDevicePins: {} }
    });

    assert.deepEqual(plain(context.screenBrightnessTargets({ name: "eDP-1" })), ["backlight:intel_backlight"]);
    assert.deepEqual(plain(context.screenBrightnessTargets("DP-1")), ["ddc:i2c-7"]);
    assert.deepEqual(plain(context.screenBrightnessTargets("HDMI-A-1")), ["software:HDMI-A-1"]);

    context.CacheData.brightnessDevicePins = { "DP-1": ["ddc:i2c-7", "backlight:intel_backlight"] };
    assert.deepEqual(plain(context.screenBrightnessTargets({ name: "DP-1" })), ["ddc:i2c-7", "backlight:intel_backlight"]);

    // With two external screens and unpinned DDC, avoid guessing the wrong external monitor
    context.CacheData.brightnessDevicePins = {};
    context.Quickshell.screens = [{ name: "eDP-1" }, { name: "DP-1" }, { name: "DP-2" }];
    assert.deepEqual(plain(context.screenBrightnessTargets({ name: "DP-1" })), ["backlight:intel_backlight"]);
});

test("adjustScreenBrightness steps groups, clamps bounds, and skips hardware writes when already at min or max", () => {
    const calls = [];
    const osdSignals = [];
    const sessionSaves = [];
    const context = service({
        Quickshell: { screens: [{ name: "DP-1" }] },
        SessionData: {
            getBrightnessExponential: () => false,
            setLastBrightnessDevice: id => sessionSaves.push(id)
        },
        devices: [
            { id: "ddc:i2c-11", class: "ddc" },
            { id: "ddc:i2c-12", class: "ddc", displayMax: 50 }
        ],
        deviceBrightness: { "ddc:i2c-11": 98, "ddc:i2c-12": 49 },
        CacheData: { brightnessDevicePins: { "DP-1": ["ddc:i2c-11", "ddc:i2c-12"] } },
        setBrightness(value, id, suppressOsd) {
            calls.push([value, id, suppressOsd]);
            context.deviceBrightness[id] = value;
            context.lastIpcDevice = id;
            context.lastIpcGroup = [];
        },
        brightnessChanged(showOsd) {
            osdSignals.push(showOsd);
        }
    });

    assert.equal(context.adjustScreenBrightness({ name: "DP-1" }, 5, 1), true);
    assert.deepEqual(calls, [[50, "ddc:i2c-12", true], [100, "ddc:i2c-11", false]]);
    assert.equal(context.currentDevice, "ddc:i2c-11");
    assert.deepEqual(sessionSaves, []);
    assert.deepEqual(plain(context.lastIpcTargets()), ["ddc:i2c-11", "ddc:i2c-12"]);

    // Already at max: no duplicate I2C write, group stays intact, OSD still pings
    calls.length = 0;
    assert.equal(context.adjustScreenBrightness({ name: "DP-1" }, 5, 1), true);
    assert.deepEqual(calls, []);
    assert.deepEqual(osdSignals, [true]);
    assert.deepEqual(plain(context.lastIpcTargets()), ["ddc:i2c-11", "ddc:i2c-12"]);

    // Clamp to hardware min (1 for ddc/backlight, never 0) and skip duplicate writes at min
    context.deviceBrightness = { "ddc:i2c-11": 3, "ddc:i2c-12": 2 };
    calls.length = 0;
    osdSignals.length = 0;
    assert.equal(context.adjustScreenBrightness({ name: "DP-1" }, 5, -1), true);
    assert.deepEqual(calls, [[1, "ddc:i2c-12", true], [1, "ddc:i2c-11", false]]);
    assert.deepEqual(plain(context.lastIpcTargets()), ["ddc:i2c-11", "ddc:i2c-12"]);

    calls.length = 0;
    assert.equal(context.adjustScreenBrightness({ name: "DP-1" }, 5, -1), true);
    assert.deepEqual(calls, []);
    assert.deepEqual(osdSignals, [true]);
    assert.deepEqual(plain(context.lastIpcTargets()), ["ddc:i2c-11", "ddc:i2c-12"]);
});

test("screenPinnedDevices resolves screen names under displayNameMode model and raw string keys", () => {
    const dp3 = { name: "DP-3", model: "G243FW" };
    const hdmi = { name: "HDMI-A-1", model: "Mi Monitor" };
    const context = service({
        Quickshell: { screens: [dp3, hdmi] },
        SettingsData: { getScreenDisplayName: screen => screen?.model || screen?.name || "" },
        devices: [{ id: "software:DP-3", class: "software" }, { id: "software:HDMI-A-1", class: "software" }],
        CacheData: { brightnessDevicePins: { G243FW: ["software:DP-3"], "Mi Monitor": ["software:HDMI-A-1"], "DP-9": ["software:DP-3"] } }
    });

    assert.equal(context.resolveScreen("DP-3"), dp3);
    assert.equal(context.resolveScreen(hdmi), hdmi);
    assert.deepEqual(plain(context.screenPinnedDevices("DP-3")), ["software:DP-3"]);
    assert.deepEqual(plain(context.screenPinnedDevices(hdmi)), ["software:HDMI-A-1"]);
    assert.deepEqual(plain(context.screenPinnedDevices("DP-9")), ["software:DP-3"]);
});

test("sliderDefaultTargets enforces explicit device, legacy fallback, and pins", () => {
    const context = service({
        Quickshell: { screens: [{ name: "DP-3" }, { name: "HDMI-A-1" }] },
        devices: [
            { id: "software:DP-3", class: "software" },
            { id: "software:HDMI-A-1", class: "software" },
            { id: "leds:kbd_backlight", class: "leds" }
        ],
        CacheData: { brightnessDevicePins: {} },
        currentDevice: "software:HDMI-A-1"
    });

    // Screen / Pinned (empty widgetDeviceName) and legacy unmarked widgetDeviceName match each monitor when unpinned
    assert.deepEqual(plain(context.sliderDefaultTargets("DP-3", "")), ["software:DP-3"]);
    assert.deepEqual(plain(context.sliderDefaultTargets("HDMI-A-1", "")), ["software:HDMI-A-1"]);
    assert.deepEqual(plain(context.sliderDefaultTargets("DP-3", "software:HDMI-A-1")), ["software:DP-3"]);

    // Legacy unmarked widgetDeviceName yields to screen pins; explicit Edit-mode device wins over pins and auto-match
    context.CacheData.brightnessDevicePins = { "DP-3": ["software:DP-3", "software:HDMI-A-1"] };
    assert.deepEqual(plain(context.sliderDefaultTargets("DP-3", "")), ["software:DP-3", "software:HDMI-A-1"]);
    assert.deepEqual(plain(context.sliderDefaultTargets("DP-3", "leds:kbd_backlight")), ["software:DP-3", "software:HDMI-A-1"]);
    assert.deepEqual(plain(context.sliderDefaultTargets("DP-3", "leds:kbd_backlight", false)), ["software:DP-3", "software:HDMI-A-1"]);
    assert.deepEqual(plain(context.sliderDefaultTargets("DP-3", "leds:kbd_backlight", true)), ["leds:kbd_backlight"]);

    // Unplugged explicit widgetDeviceName falls back cleanly to pins -> matched -> currentDevice -> default
    assert.deepEqual(plain(context.sliderDefaultTargets("DP-3", "ddc:unplugged", true)), ["software:DP-3", "software:HDMI-A-1"]);

    // Ambiguous 2x external DDC falls back to widgetDeviceName -> currentDevice -> getDefaultDevice()
    context.CacheData.brightnessDevicePins = {};
    context.devices = [
        { id: "ddc:i2c-1", class: "ddc" },
        { id: "ddc:i2c-2", class: "ddc" }
    ];
    context.currentDevice = "ddc:i2c-2";
    assert.deepEqual(plain(context.sliderDefaultTargets("DP-3", "ddc:i2c-1")), ["ddc:i2c-1"]);
    assert.deepEqual(plain(context.sliderDefaultTargets("DP-3", "")), ["ddc:i2c-2"]);
    context.currentDevice = "";
    assert.deepEqual(plain(context.sliderDefaultTargets("DP-3", "")), ["ddc:i2c-1"]);

    // Unavailable service/empty devices return empty targets
    context.brightnessAvailable = false;
    assert.deepEqual(plain(context.sliderDefaultTargets("DP-3", "ddc:i2c-1", true)), []);
});

test("state updates refresh devices current and percentage while preserving displayMax cache", () => {
    const context = service();

    context.updateFromBrightnessState({
        devices: [
            { id: "leds:ASUS::KBD_BACKLIGHT", class: "leds", current: 1, currentPercent: 33, max: 3, backend: "sysfs" },
            { id: "ddc:i2c-4", class: "ddc", current: 40, currentPercent: 80, max: 50, backend: "ddc" }
        ]
    });
    assert.equal(context.currentDevice, "ddc:i2c-4");
    assert.equal(context.devices[1].current, 40);
    assert.equal(context.devices[1].percentage, 80);
    assert.equal(context.devices[1].displayMax, 50);

    context.updateFromBrightnessState({
        devices: [
            { id: "leds:ASUS::KBD_BACKLIGHT", class: "leds", current: 2, currentPercent: 67, max: 3, backend: "sysfs" },
            { id: "ddc:i2c-4", class: "ddc", current: 25, currentPercent: 50, max: 100, backend: "ddc" }
        ]
    });
    assert.equal(context.devices[1].current, 25);
    assert.equal(context.devices[1].percentage, 50);
    assert.equal(context.devices[1].displayMax, 50);

    context.updateSingleDevice({ id: "ddc:i2c-4", class: "ddc", current: 45, currentPercent: 90, max: 100, backend: "ddc" });
    assert.equal(context.devices[1].current, 45);
    assert.equal(context.devices[1].percentage, 90);
    assert.equal(context.devices[1].displayMax, 50);
});

test("discrete LED and coarse backlight classification, raw bounds, unit, and updateSingleDevice LED refresh", () => {
    const osdEvents = [];
    const context = service({
        brightnessChanged(showOsd, ids) {
            osdEvents.push([showOsd, plain(ids)]);
        }
    });

    context.updateFromBrightnessState({
        devices: [
            { id: "leds:dell::kbd_backlight", class: "leds", min: 0, current: 1, currentPercent: 1, max: 2, backend: "sysfs" },
            { id: "leds:tpacpi::kbd_backlight", class: "leds", min: 0, current: 0, currentPercent: 0, max: 1, backend: "sysfs" },
            { id: "backlight:acpi_video0", class: "backlight", min: 1, current: 3, currentPercent: 51, max: 5, backend: "sysfs" },
            { id: "backlight:fixed_panel", class: "backlight", min: 1, current: 1, currentPercent: 100, max: 1, backend: "sysfs" },
            { id: "software:DP-1", class: "software", min: 0, current: 5, currentPercent: 5, max: 5, backend: "gamma" }
        ]
    });

    const [dell, binary, acpi, fixed, sw] = context.devices;
    assert.equal(context.isDiscreteDevice(dell), true);
    assert.equal(context.brightnessMinimum(dell), 0);
    assert.equal(context.brightnessMaximum(dell), 2);
    assert.equal(context.brightnessUnit(dell), "");
    assert.equal(context.deviceBrightness["leds:dell::kbd_backlight"], 1);

    assert.equal(context.isDiscreteDevice(binary), true);
    assert.equal(context.brightnessMinimum(binary), 0);
    assert.equal(context.brightnessMaximum(binary), 1);

    assert.equal(context.isDiscreteDevice(acpi), true);
    assert.equal(context.brightnessMinimum(acpi), 1);
    assert.equal(context.brightnessMaximum(acpi), 5);
    assert.equal(context.brightnessUnit(acpi), "");
    assert.equal(context.deviceBrightness["backlight:acpi_video0"], 3);

    assert.equal(context.isDiscreteDevice(fixed), false);
    assert.equal(context.isDiscreteDevice(sw), false);

    context.updateSingleDevice({ id: "leds:dell::kbd_backlight", class: "leds", min: 0, current: 2, currentPercent: 100, max: 2, backend: "sysfs" });
    assert.equal(context.deviceBrightness["leds:dell::kbd_backlight"], 2);
    assert.equal(context.devices[0].current, 2);
    assert.deepEqual(osdEvents, [[true, ["leds:dell::kbd_backlight"]]]);
});

test("unread boot DDC max=0 does not poison deviceMaxCache before delayed VCP reread", () => {
    const context = service();

    context.updateFromBrightnessState({
        devices: [{ id: "ddc:i2c-4", class: "ddc", min: 1, current: 0, currentPercent: 0, max: 0, backend: "ddc" }]
    });
    assert.equal(context.deviceMaxCache["ddc:i2c-4"], undefined);
    assert.equal(context.usesRawScale(context.devices[0]), false);

    context.updateFromBrightnessState({
        devices: [{ id: "ddc:i2c-4", class: "ddc", min: 1, current: 35, currentPercent: 70, max: 50, backend: "ddc" }]
    });
    assert.equal(context.deviceMaxCache["ddc:i2c-4"], 50);
    assert.equal(context.devices[0].displayMax, 50);
    assert.equal(context.usesRawScale(context.devices[0]), true);
    assert.equal(context.deviceBrightness["ddc:i2c-4"], 35);
});

test("setBrightness sends raw value for discrete and non-100 DDC and percent for continuous devices", () => {
    const requests = [];
    const context = service({
        DMSService: {
            isConnected: true,
            sendRequest(method, params) {
                requests.push([method, plain(params)]);
            }
        }
    });

    context.updateFromBrightnessState({
        devices: [
            { id: "leds:dell::kbd_backlight", class: "leds", min: 0, current: 0, currentPercent: 0, max: 2, backend: "sysfs" },
            { id: "ddc:i2c-4", class: "ddc", min: 1, current: 25, currentPercent: 50, max: 50, backend: "ddc" },
            { id: "ddc:i2c-5", class: "ddc", min: 1, current: 50, currentPercent: 50, max: 100, backend: "ddc" },
            { id: "backlight:intel_backlight", class: "backlight", min: 1, current: 600, currentPercent: 50, max: 1200, backend: "sysfs" }
        ]
    });

    context.setBrightness(2, "leds:dell::kbd_backlight", true);
    context.setBrightness(37, "ddc:i2c-4", true);
    context.setBrightness(80, "ddc:i2c-5", true);
    context.setBrightness(75, "backlight:intel_backlight", true);

    assert.deepEqual(requests, [
        ["brightness.setBrightness", { device: "leds:dell::kbd_backlight", value: 2 }],
        ["brightness.setBrightness", { device: "ddc:i2c-4", value: 37 }],
        ["brightness.setBrightness", { device: "ddc:i2c-5", percent: 80 }],
        ["brightness.setBrightness", { device: "backlight:intel_backlight", percent: 75 }]
    ]);
});

test("sequence-gated setBrightness error rollback ignores stale failures and recovers latest failure", () => {
    const callbacks = [];
    let stateRequests = 0;
    const context = service({
        DMSService: {
            isConnected: true,
            sendRequest(method, _params, cb) {
                if (method === "brightness.setBrightness")
                    callbacks.push(cb);
                else if (method === "brightness.getState")
                    stateRequests++;
            }
        }
    });

    context.updateFromBrightnessState({
        devices: [{ id: "leds:dell::kbd_backlight", class: "leds", min: 0, current: 0, currentPercent: 0, max: 2, backend: "sysfs" }]
    });

    context.setBrightness(1, "leds:dell::kbd_backlight", true);
    context.setBrightness(2, "leds:dell::kbd_backlight", true);
    assert.equal(context.isDeviceUserControlled("leds:dell::kbd_backlight"), true);

    callbacks[0]({ error: "stale error" });
    assert.equal(stateRequests, 0);
    assert.equal(context.isDeviceUserControlled("leds:dell::kbd_backlight"), true);

    callbacks[1]({ error: "latest error" });
    assert.equal(stateRequests, 1);
    assert.equal(context.isDeviceUserControlled("leds:dell::kbd_backlight"), false);
});

test("effectiveStep and adjustScreenBrightness step discrete by 1, medium spans without stalling, and honor quietOsd and root.suppressOsd", () => {
    const sent = [];
    const osdPings = [];
    const context = service({
        Quickshell: { screens: [{ name: "eDP-1" }] },
        CacheData: { brightnessDevicePins: { "eDP-1": ["leds:dell::kbd_backlight"] } },
        DMSService: {
            isConnected: true,
            sendRequest(_method, params) {
                sent.push(plain(params));
            }
        },
        brightnessChanged(showOsd, ids) {
            osdPings.push([showOsd, plain(ids)]);
        }
    });

    context.updateFromBrightnessState({
        devices: [
            { id: "leds:dell::kbd_backlight", class: "leds", min: 0, current: 0, currentPercent: 0, max: 2, backend: "sysfs" },
            { id: "backlight:coarse20", class: "backlight", min: 1, current: 10, currentPercent: 48, max: 20, backend: "sysfs" },
            { id: "leds:pwm255", class: "leds", min: 0, current: 0, currentPercent: 0, max: 255, backend: "sysfs" }
        ]
    });

    assert.equal(context.effectiveStep(context.devices[0], 5, 0, 1), 1);
    assert.equal(context.effectiveStep(context.devices[1], 1, 48, 1), 6);
    assert.equal(context.effectiveStep(context.devices[2], 1, 0, 1), 1);
    assert.equal(context.effectiveStep(context.devices[2], 1, 1, -1), 1);

    context.adjustScreenBrightness("eDP-1", 5, 1, true);
    assert.equal(context.deviceBrightness["leds:dell::kbd_backlight"], 1);
    assert.deepEqual(osdPings, []);

    context.adjustScreenBrightness("eDP-1", 5, 1, true);
    assert.equal(context.deviceBrightness["leds:dell::kbd_backlight"], 2);
    context.adjustScreenBrightness("eDP-1", 5, 1, true);
    assert.deepEqual(osdPings, []);

    context.suppressOsd = true;
    context.adjustScreenBrightness("eDP-1", 5, 1, false);
    assert.deepEqual(osdPings, []);

    context.suppressOsd = false;
    context.adjustScreenBrightness("eDP-1", 5, 1, false);
    assert.deepEqual(osdPings, [[true, ["leds:dell::kbd_backlight"]]]);
    assert.equal(sent.length, 2);
});

test("getDevicePercent and brightnessIconName normalize discrete, non-100 DDC, and continuous devices", () => {
    const context = service();
    context.updateFromBrightnessState({
        devices: [
            { id: "leds:dell::kbd_backlight", class: "leds", min: 0, current: 1, currentPercent: 1, max: 2, backend: "sysfs" },
            { id: "backlight:acpi_video0", class: "backlight", min: 1, current: 1, currentPercent: 1, max: 5, backend: "sysfs" },
            { id: "ddc:i2c-4", class: "ddc", min: 1, current: 25, currentPercent: 50, max: 50, backend: "ddc" },
            { id: "backlight:intel_backlight", class: "backlight", min: 1, current: 750, currentPercent: 75, max: 1000, backend: "sysfs" }
        ]
    });

    assert.equal(context.getDevicePercent("leds:dell::kbd_backlight"), 50);
    context.deviceBrightness["leds:dell::kbd_backlight"] = 2;
    assert.equal(context.getDevicePercent("leds:dell::kbd_backlight"), 100);

    assert.equal(context.getDevicePercent("backlight:acpi_video0"), 1);
    assert.equal(context.brightnessIconName(context.devices[1], 1), "brightness_low");
    assert.equal(context.brightnessIconName(context.devices[1], 3), "brightness_medium");
    assert.equal(context.brightnessIconName(context.devices[1], 5), "brightness_high");

    assert.equal(context.getDevicePercent("ddc:i2c-4"), 50);
    assert.equal(context.getDevicePercent("backlight:intel_backlight"), 75);
});

test("persisted exponential flags are ignored on discrete devices and ipc handlers enforce discrete rules", () => {
    const expState = { "leds:dell::kbd_backlight": true, "ddc:i2c-4": false };
    const sent = [];
    const context = service({
        SessionData: {
            lastBrightnessDevice: "",
            getBrightnessExponential: id => !!expState[id],
            getBrightnessExponent: () => 2.0,
            setBrightnessExponential(id, val) {
                expState[id] = val;
            },
            setBrightnessUserSetValue() {},
            clearBrightnessUserSetValue() {},
            setLastBrightnessDevice() {}
        },
        DMSService: {
            isConnected: true,
            sendRequest(_method, params) {
                sent.push(plain(params));
            }
        }
    });

    context.updateFromBrightnessState({
        devices: [
            { id: "leds:dell::kbd_backlight", class: "leds", min: 0, current: 0, currentPercent: 0, max: 2, backend: "sysfs" },
            { id: "ddc:i2c-4", class: "ddc", min: 1, current: 25, currentPercent: 50, max: 50, backend: "ddc" }
        ]
    });

    const dell = context.devices[0];
    assert.equal(context.isExponentialForDevice(dell), false);
    assert.equal(context.brightnessMinimum(dell), 0);
    assert.equal(context.brightnessMaximum(dell), 2);
    assert.equal(context.ipcList().includes("[exponential]"), false);
    assert.equal(context.ipcEnableExponential("leds:dell::kbd_backlight"), "Exponential mode is not supported for discrete device: leds:dell::kbd_backlight");
    assert.equal(context.ipcToggleExponential("leds:dell::kbd_backlight"), "Exponential mode is not supported for discrete device: leds:dell::kbd_backlight");

    assert.equal(context.ipcIncrement("5", "leds:dell::kbd_backlight"), "Brightness increased by 1 on leds:dell::kbd_backlight");
    assert.equal(context.deviceBrightness["leds:dell::kbd_backlight"], 1);
    assert.equal(context.ipcSet("2", "leds:dell::kbd_backlight"), "Brightness set to 2 on leds:dell::kbd_backlight");
    assert.equal(context.ipcStatus(), "Device: leds:dell::kbd_backlight - Brightness: 2");
    assert.equal(context.ipcDecrement("5", "leds:dell::kbd_backlight"), "Brightness decreased by 1 on leds:dell::kbd_backlight");
    assert.equal(context.deviceBrightness["leds:dell::kbd_backlight"], 1);
    assert.equal(context.ipcIncrement("abc", "leds:dell::kbd_backlight"), "Invalid step value: abc");

    assert.equal(context.ipcEnableExponential("ddc:i2c-4"), "Exponential mode enabled for ddc:i2c-4");
    assert.equal(context.usesRawScale(context.devices[1]), false);
    assert.equal(context.brightnessUnit(context.devices[1]), "%");
    assert.equal(sent[0].value, 1);
});

test("mixed discrete and continuous group maps endpoints and preserves user-controlled drag values", () => {
    const sent = [];
    const context = service({
        DMSService: {
            isConnected: true,
            sendRequest(_method, params) {
                sent.push(plain(params));
            }
        }
    });

    context.updateFromBrightnessState({
        devices: [
            { id: "backlight:intel", class: "backlight", min: 1, current: 50, currentPercent: 50, max: 100, backend: "sysfs" },
            { id: "leds:dell::kbd_backlight", class: "leds", min: 0, current: 0, currentPercent: 0, max: 2, backend: "sysfs" }
        ]
    });

    context.setGroupBrightness(51, ["backlight:intel", "leds:dell::kbd_backlight"], true);
    assert.deepEqual(sent, [
        { device: "leds:dell::kbd_backlight", value: 1 },
        { device: "backlight:intel", percent: 51 }
    ]);

    context.updateFromBrightnessState({
        devices: [
            { id: "backlight:intel", class: "backlight", min: 1, current: 10, currentPercent: 10, max: 100, backend: "sysfs" },
            { id: "leds:dell::kbd_backlight", class: "leds", min: 0, current: 0, currentPercent: 0, max: 2, backend: "sysfs" }
        ]
    });
    assert.equal(context.deviceBrightness["backlight:intel"], 51);
    assert.equal(context.deviceBrightness["leds:dell::kbd_backlight"], 1);
});

test("exponential setBrightness error clears deviceBrightnessUserSet and SessionData before rollback", () => {
    const callbacks = [];
    const cleared = [];
    const saved = [];
    const context = service({
        SessionData: {
            lastBrightnessDevice: "",
            getBrightnessExponential: id => id === "backlight:intel",
            getBrightnessExponent: () => 2.0,
            setBrightnessExponential() {},
            setBrightnessUserSetValue(id, val) {
                saved.push([id, val]);
            },
            clearBrightnessUserSetValue(id) {
                cleared.push(id);
            },
            setLastBrightnessDevice() {}
        },
        linearToExponential: linear => Math.round(Math.pow(linear / 100, 0.5) * 100),
        DMSService: {
            isConnected: true,
            sendRequest(method, _params, cb) {
                if (method === "brightness.setBrightness")
                    callbacks.push(cb);
                else if (method === "brightness.getState")
                    cb({
                        result: {
                            devices: [{ id: "backlight:intel", class: "backlight", min: 1, current: 25, currentPercent: 25, max: 100, backend: "sysfs" }]
                        }
                    });
            }
        }
    });

    context.updateFromBrightnessState({
        devices: [{ id: "backlight:intel", class: "backlight", min: 1, current: 25, currentPercent: 25, max: 100, backend: "sysfs" }]
    });

    context.setBrightness(80, "backlight:intel", true);
    assert.deepEqual(saved, [["backlight:intel", 80]]);
    assert.equal(context.deviceBrightnessUserSet["backlight:intel"], 80);

    callbacks[0]({ error: "write failed" });
    assert.deepEqual(cleared, ["backlight:intel"]);
    assert.equal(context.deviceBrightnessUserSet["backlight:intel"], undefined);
    assert.equal(context.deviceBrightness["backlight:intel"], 50);
});

test("setBrightness ignores NaN without mutating deviceBrightness or sending IPC", () => {
    let calls = 0;
    const context = service({
        DMSService: {
            isConnected: true,
            sendRequest() {
                calls++;
            }
        }
    });

    context.updateFromBrightnessState({
        devices: [{ id: "backlight:intel", class: "backlight", min: 1, current: 40, currentPercent: 40, max: 100, backend: "sysfs" }]
    });

    context.setBrightness(NaN, "backlight:intel", true);
    assert.equal(context.deviceBrightness["backlight:intel"], 40);
    assert.equal(calls, 0);
});

test("ipcIncrement and ipcDecrement reject non-positive step values without mutating brightness", () => {
    let calls = 0;
    const context = service({
        DMSService: {
            isConnected: true,
            sendRequest() {
                calls++;
            }
        }
    });

    context.updateFromBrightnessState({
        devices: [{ id: "backlight:intel", class: "backlight", min: 1, current: 40, currentPercent: 40, max: 100, backend: "sysfs" }]
    });

    assert.equal(context.ipcIncrement("-5", "backlight:intel"), "Invalid step value: -5");
    assert.equal(context.ipcDecrement("0", "backlight:intel"), "Invalid step value: 0");
    assert.equal(context.deviceBrightness["backlight:intel"], 40);
    assert.equal(calls, 0);
});

test("ipcStatus reports lastIpcDevice rather than stale currentDevice", () => {
    const context = service({
        currentDevice: "backlight:intel",
        lastIpcDevice: "ddc:i2c-4",
        deviceBrightness: { "backlight:intel": 30, "ddc:i2c-4": 75 }
    });
    context.devices = [
        { id: "backlight:intel", class: "backlight", min: 1, max: 100, displayMax: 100 },
        { id: "ddc:i2c-4", class: "ddc", min: 1, max: 100, displayMax: 100 }
    ];

    assert.equal(context.ipcStatus(), "Device: ddc:i2c-4 - Brightness: 75%");
});

test("ipcEnableExponential and ipcToggleExponential reject software devices", () => {
    const expCalls = [];
    const context = service({
        SessionData: {
            lastBrightnessDevice: "",
            getBrightnessExponential: () => false,
            getBrightnessExponent: () => 2.0,
            setBrightnessExponential(id, val) {
                expCalls.push([id, val]);
            },
            setBrightnessUserSetValue() {},
            clearBrightnessUserSetValue() {},
            setLastBrightnessDevice() {}
        }
    });

    context.updateFromBrightnessState({
        devices: [{ id: "software:DP-1", class: "software", min: 0, current: 50, currentPercent: 50, max: 100, backend: "gamma" }]
    });

    assert.equal(context.ipcEnableExponential("software:DP-1"), "Exponential mode is not supported for software device: software:DP-1");
    assert.equal(context.ipcToggleExponential("software:DP-1"), "Exponential mode is not supported for software device: software:DP-1");
    assert.deepEqual(expCalls, []);
});
