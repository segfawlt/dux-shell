pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.Common
import qs.Services
import "../Common/QmlUtils.js" as QmlUtils

Singleton {
    id: root
    readonly property var log: Log.scoped("BrightnessService")

    property bool brightnessAvailable: devices.length > 0
    property var devices: []
    property var deviceBrightness: ({})
    property var deviceBrightnessUserSet: ({})
    property var deviceMaxCache: ({})
    property var userControlledDevices: ({})
    property var pendingOsdDevices: ({})
    property var pendingRequestSeq: ({})
    property int brightnessVersion: 0
    property string currentDevice: ""
    property string lastIpcDevice: ""
    property var lastIpcGroup: []
    property int brightnessLevel: {
        brightnessVersion;
        const deviceToUse = lastIpcDevice === "" ? getDefaultDevice() : (lastIpcDevice || currentDevice);
        if (!deviceToUse) {
            return 50;
        }

        return getDeviceBrightness(deviceToUse);
    }
    property bool brightnessInitialized: false
    property bool suppressOsd: true

    signal brightnessChanged(bool showOsd, var deviceIds)
    signal deviceSwitched

    function markDeviceUserControlled(deviceId) {
        const newControlled = Object.assign({}, userControlledDevices);
        newControlled[deviceId] = Date.now();
        userControlledDevices = newControlled;
    }

    function isDeviceUserControlled(deviceId) {
        const controlTime = userControlledDevices[deviceId];
        if (!controlTime) {
            return false;
        }
        return (Date.now() - controlTime) < 1000;
    }

    function clearDeviceUserControlled(deviceId) {
        const newControlled = Object.assign({}, userControlledDevices);
        delete newControlled[deviceId];
        userControlledDevices = newControlled;
    }

    function markDevicePendingOsd(deviceId) {
        const newPending = Object.assign({}, pendingOsdDevices);
        newPending[deviceId] = true;
        pendingOsdDevices = newPending;
    }

    function clearDevicePendingOsd(deviceId) {
        const newPending = Object.assign({}, pendingOsdDevices);
        delete newPending[deviceId];
        pendingOsdDevices = newPending;
    }

    function deviceMinFloor(deviceInfo) {
        if (Number.isInteger(deviceInfo?.min))
            return deviceInfo.min;
        return (deviceInfo?.class === "backlight" || deviceInfo?.class === "ddc") ? 1 : 0;
    }

    function isDiscreteDevice(deviceInfo) {
        if (!deviceInfo || deviceInfo.class === "software")
            return false;
        const min = deviceMinFloor(deviceInfo);
        const upper = deviceInfo.displayMax || deviceInfo.max || 0;
        return upper > min && (upper - min) <= 10;
    }

    function isExponentialForDevice(deviceInfo) {
        return !!deviceInfo && deviceInfo.class !== "software" && !isDiscreteDevice(deviceInfo) && SessionData.getBrightnessExponential(deviceInfo.id);
    }

    function usesRawScale(deviceInfo) {
        if (!deviceInfo || isExponentialForDevice(deviceInfo))
            return false;
        if (isDiscreteDevice(deviceInfo))
            return true;
        const upper = deviceInfo.displayMax || deviceInfo.max || 0;
        return deviceInfo.class === "ddc" && upper > 0 && upper !== 100;
    }

    function resolveDisplayMax(rawDevice) {
        const cachedMax = deviceMaxCache[rawDevice.id];
        if (cachedMax)
            return cachedMax;
        if (rawDevice.class === "ddc")
            return rawDevice.max > 0 ? rawDevice.max : 0;
        const min = deviceMinFloor(rawDevice);
        const isDiscreteRaw = rawDevice.class !== "software" && rawDevice.max > min && (rawDevice.max - min) <= 10;
        return isDiscreteRaw ? rawDevice.max : 100;
    }

    function normalizeDevice(device, displayMax) {
        return {
            "id": device.id,
            "name": device.id,
            "class": device.class,
            "min": deviceMinFloor(device),
            "current": device.current,
            "percentage": device.currentPercent,
            "max": device.max,
            "backend": device.backend,
            "displayMax": displayMax
        };
    }

    function stateValueForDevice(rawDevice, storedDevice, checkUserSetDrift) {
        if (isExponentialForDevice(storedDevice)) {
            const userSetValue = deviceBrightnessUserSet[rawDevice.id];
            if (userSetValue !== undefined) {
                if (checkUserSetDrift) {
                    const exponent = SessionData.getBrightnessExponent(rawDevice.id);
                    const expectedHardware = Math.round(Math.pow(userSetValue / 100.0, exponent) * 100.0);
                    if (Math.abs(rawDevice.currentPercent - expectedHardware) > 2) {
                        const newUserSet = Object.assign({}, deviceBrightnessUserSet);
                        delete newUserSet[rawDevice.id];
                        deviceBrightnessUserSet = newUserSet;
                        SessionData.clearBrightnessUserSetValue(rawDevice.id);
                        return linearToExponential(rawDevice.currentPercent, rawDevice.id);
                    }
                }
                return userSetValue;
            }
            return linearToExponential(rawDevice.currentPercent, rawDevice.id);
        }
        if (usesRawScale(storedDevice)) {
            const min = deviceMinFloor(storedDevice);
            const upper = storedDevice.displayMax || rawDevice.max || 0;
            if (upper <= 0)
                return min;
            if (rawDevice.max === upper)
                return Math.max(min, Math.min(upper, rawDevice.current));
            if (Number.isFinite(rawDevice.current) && rawDevice.current >= min && rawDevice.current <= upper && Math.abs(Math.round((rawDevice.current / upper) * 100) - rawDevice.currentPercent) <= 1)
                return rawDevice.current;
            return Math.max(min, Math.min(upper, Math.round((rawDevice.currentPercent / 100) * upper)));
        }
        return rawDevice.currentPercent;
    }

    function updateSingleDevice(device) {
        const isUserControlled = isDeviceUserControlled(device.id);
        if (isUserControlled) {
            return;
        }

        const cachedMax = deviceMaxCache[device.id];
        const displayMax = resolveDisplayMax(device);
        const storedDevice = normalizeDevice(device, displayMax);
        const deviceIndex = devices.findIndex(d => d.id === device.id);
        if (deviceIndex !== -1) {
            if (displayMax > 0 && !cachedMax) {
                const newCache = Object.assign({}, deviceMaxCache);
                newCache[device.id] = displayMax;
                deviceMaxCache = newCache;
            }

            const newDevices = [...devices];
            newDevices[deviceIndex] = storedDevice;
            devices = newDevices;
        }

        const displayValue = stateValueForDevice(device, storedDevice, true);

        const oldValue = deviceBrightness[device.id];
        const newBrightness = Object.assign({}, deviceBrightness);
        newBrightness[device.id] = displayValue;
        deviceBrightness = newBrightness;
        brightnessVersion++;

        const isPendingOsd = pendingOsdDevices[device.id] === true;
        if (isPendingOsd) {
            clearDevicePendingOsd(device.id);
            brightnessChanged(true, [device.id]);
            return;
        }

        if (!brightnessInitialized || oldValue === displayValue) {
            return;
        }
        if (suppressOsd) {
            return;
        }
        brightnessChanged(true, [device.id]);
    }

    function updateFromBrightnessState(state) {
        if (!state || !state.devices) {
            return;
        }

        const newMaxCache = Object.assign({}, deviceMaxCache);
        devices = state.devices.map(d => {
            const cachedMax = deviceMaxCache[d.id];
            const displayMax = resolveDisplayMax(d);
            if (displayMax > 0 && !cachedMax) {
                newMaxCache[d.id] = displayMax;
            }
            return normalizeDevice(d, displayMax);
        });
        deviceMaxCache = newMaxCache;

        const newBrightness = {};
        const changedIds = [];

        for (let i = 0; i < state.devices.length; i++) {
            const rawDevice = state.devices[i];
            const storedDevice = devices[i];
            const oldValue = deviceBrightness[rawDevice.id];

            if (isDeviceUserControlled(rawDevice.id) && (rawDevice.id in deviceBrightness)) {
                newBrightness[rawDevice.id] = deviceBrightness[rawDevice.id];
                continue;
            }

            const newValue = stateValueForDevice(rawDevice, storedDevice, false);
            newBrightness[rawDevice.id] = newValue;
            if (oldValue !== undefined && oldValue !== newValue) {
                changedIds.push(rawDevice.id);
            }
        }
        deviceBrightness = newBrightness;
        brightnessVersion++;

        brightnessAvailable = devices.length > 0;

        if (devices.length > 0 && !currentDevice) {
            const lastDevice = SessionData.lastBrightnessDevice || "";
            const deviceExists = devices.some(d => d.id === lastDevice);
            if (deviceExists) {
                setCurrentDevice(lastDevice, false);
            } else {
                const nonKbdDevice = devices.find(d => !d.id.toLowerCase().includes("kbd"));
                const defaultDevice = internalPanelDevice() || nonKbdDevice || devices[0];
                setCurrentDevice(defaultDevice.id, false);
            }
        }

        const shouldShowOsd = brightnessInitialized && changedIds.length > 0 && !suppressOsd;

        if (!brightnessInitialized) {
            brightnessInitialized = true;
        }

        if (shouldShowOsd) {
            brightnessChanged(true, changedIds);
        }
    }

    function setBrightness(percentage, device, suppressOsd) {
        const actualDevice = device === "" ? getDefaultDevice() : (device || currentDevice || getDefaultDevice());
        if (!actualDevice) {
            log.warn("No device selected for brightness change");
            return;
        }

        if (actualDevice !== lastIpcDevice) {
            lastIpcDevice = actualDevice;
        }
        if (lastIpcGroup.length > 0)
            lastIpcGroup = [];

        const deviceInfo = getCurrentDeviceInfoByName(actualDevice);
        const isExponential = isExponentialForDevice(deviceInfo);
        const rawMode = usesRawScale(deviceInfo);
        const minValue = brightnessMinimum(deviceInfo);
        const maxValue = brightnessMaximum(deviceInfo);

        if (maxValue <= 0) {
            log.warn("Invalid max value for device", actualDevice, "- skipping brightness change");
            return;
        }

        const numericValue = Number(percentage);
        if (!Number.isFinite(numericValue))
            return;
        const clampedValue = Math.round(Math.max(minValue, Math.min(maxValue, numericValue)));

        if (!DMSService.isConnected) {
            log.warn("Not connected to DMS");
            return;
        }

        const isLedDevice = deviceInfo?.class === "leds";

        if (suppressOsd) {
            markDeviceUserControlled(actualDevice);
        } else if (!isLedDevice) {
            markDevicePendingOsd(actualDevice);
        }

        const newBrightness = Object.assign({}, deviceBrightness);
        newBrightness[actualDevice] = clampedValue;
        deviceBrightness = newBrightness;
        brightnessVersion++;

        if (isLedDevice && !suppressOsd) {
            brightnessChanged(true, [actualDevice]);
        }

        if (isExponential) {
            const newUserSet = Object.assign({}, deviceBrightnessUserSet);
            newUserSet[actualDevice] = clampedValue;
            deviceBrightnessUserSet = newUserSet;
            SessionData.setBrightnessUserSetValue(actualDevice, clampedValue);
        }

        const params = rawMode ? {
            "device": actualDevice,
            "value": clampedValue
        } : {
            "device": actualDevice,
            "percent": clampedValue
        };
        if (isExponential) {
            params.exponential = true;
            params.exponent = SessionData.getBrightnessExponent(actualDevice);
        }

        const nextSeq = (pendingRequestSeq[actualDevice] || 0) + 1;
        const newSeq = Object.assign({}, pendingRequestSeq);
        newSeq[actualDevice] = nextSeq;
        pendingRequestSeq = newSeq;

        DMSService.sendRequest("brightness.setBrightness", params, response => {
            if (response.error) {
                log.error("Failed to set brightness:", response.error);
                ToastService.showError(I18n.tr("Failed to set brightness"), response.error, "", "brightness");
                if (pendingRequestSeq[actualDevice] === nextSeq) {
                    clearDeviceUserControlled(actualDevice);
                    clearDevicePendingOsd(actualDevice);
                    if (Object.prototype.hasOwnProperty.call(deviceBrightnessUserSet, actualDevice) || isExponential) {
                        const nextUserSet = Object.assign({}, deviceBrightnessUserSet);
                        delete nextUserSet[actualDevice];
                        deviceBrightnessUserSet = nextUserSet;
                        SessionData.clearBrightnessUserSetValue(actualDevice);
                    }
                    requestBrightnessState();
                }
            } else {
                ToastService.dismissCategory("brightness");
            }
        });
    }

    function setGroupBrightness(percentage, deviceIds, suppressOsd) {
        const lead = getCurrentDeviceInfoByName(deviceIds[0]);
        const leadMin = brightnessMinimum(lead);
        const leadMax = brightnessMaximum(lead);
        const ratio = leadMax > leadMin ? Math.max(0, Math.min(1, (percentage - leadMin) / (leadMax - leadMin))) : 1;

        for (const id of deviceIds.slice(1)) {
            const info = getCurrentDeviceInfoByName(id);
            const min = brightnessMinimum(info);
            setBrightness(Math.round(min + ratio * (brightnessMaximum(info) - min)), id, true);
        }
        setBrightness(percentage, deviceIds[0], suppressOsd);
        lastIpcGroup = deviceIds;
    }

    function lastIpcTargets() {
        return lastIpcGroup.length > 1 && lastIpcGroup[0] === lastIpcDevice ? lastIpcGroup : [lastIpcDevice];
    }

    function setCurrentDevice(deviceName, saveToSession = false) {
        if (currentDevice === deviceName) {
            return;
        }

        currentDevice = deviceName;
        lastIpcDevice = deviceName;

        if (saveToSession) {
            SessionData.setLastBrightnessDevice(deviceName);
        }

        deviceSwitched();
    }

    function getDeviceBrightness(deviceName) {
        if (!deviceName) {
            return 50;
        }

        if (deviceName in deviceBrightness) {
            return deviceBrightness[deviceName];
        }

        return 50;
    }

    function linearToExponential(linearPercent, deviceName) {
        const exponent = SessionData.getBrightnessExponent(deviceName);
        const hardwarePercent = linearPercent / 100.0;
        const normalizedPercent = Math.pow(hardwarePercent, 1.0 / exponent);
        return Math.round(normalizedPercent * 100.0);
    }

    function internalPanelActive() {
        return Quickshell.screens.some(s => isInternalPanelName(s.name));
    }

    function isInternalPanelName(name) {
        return /^(eDP|LVDS|DSI)/i.test(name);
    }

    function internalPanelDevice() {
        if (!internalPanelActive())
            return null;
        return devices.find(d => d.class === "backlight") || devices.find(d => d.class === "software" && isInternalPanelName(d.id.split(":").pop())) || null;
    }

    function getDefaultDevice() {
        const internal = internalPanelDevice();
        if (internal)
            return internal.id;
        const nonKbdDevice = devices.find(d => d.class !== "backlight" && !d.id.toLowerCase().includes("kbd"));
        if (nonKbdDevice)
            return nonKbdDevice.id;
        return devices.length > 0 ? devices[0].id : "";
    }

    function pinnedDevices(pinKey) {
        if (!pinKey)
            return [];
        const pinned = QmlUtils.normalizePinList((CacheData.brightnessDevicePins || {})[pinKey]);
        return pinned.filter(id => devices.some(d => d.id === id));
    }

    function resolveScreen(screen) {
        if (typeof screen !== "string")
            return screen ?? null;
        return (Quickshell.screens || []).find(s => s.name === screen) ?? null;
    }

    function screenPinnedDevices(screen) {
        const resolved = resolveScreen(screen);
        if (resolved)
            return pinnedDevices(SettingsData.getScreenDisplayName(resolved));
        return typeof screen === "string" ? pinnedDevices(screen) : [];
    }

    function screenMatchedDevice(screen) {
        const resolved = resolveScreen(screen);
        const screenName = resolved?.name || (typeof screen === "string" ? screen : "");
        if (!screenName)
            return "";
        if (isInternalPanelName(screenName)) {
            const internal = internalPanelDevice();
            if (internal)
                return internal.id;
        }
        const software = devices.find(d => d.class === "software" && d.id.split(":").pop() === screenName);
        if (software)
            return software.id;
        if (!isInternalPanelName(screenName)) {
            const externalScreens = (Quickshell.screens || []).filter(s => !isInternalPanelName(s.name));
            const ddcDevices = devices.filter(d => d.class === "ddc");
            if (externalScreens.length === 1 && ddcDevices.length === 1)
                return ddcDevices[0].id;
        }
        return "";
    }

    function screenAutoTargets(screen) {
        const pinned = screenPinnedDevices(screen);
        if (pinned.length > 0)
            return pinned;
        const matched = screenMatchedDevice(screen);
        return matched ? [matched] : [];
    }

    function screenBrightnessTargets(screen) {
        const targets = screenAutoTargets(screen);
        if (targets.length > 0)
            return targets;
        const fallback = getDefaultDevice();
        return fallback ? [fallback] : [];
    }

    function sliderDefaultTargets(screen, widgetDeviceName, explicitDevice = false) {
        if (!brightnessAvailable || !devices || devices.length === 0)
            return [];
        if (explicitDevice && widgetDeviceName && getCurrentDeviceInfoByName(widgetDeviceName))
            return [widgetDeviceName];
        const targets = screenAutoTargets(screen);
        if (targets.length > 0)
            return targets;
        if (widgetDeviceName && getCurrentDeviceInfoByName(widgetDeviceName))
            return [widgetDeviceName];
        if (currentDevice && getCurrentDeviceInfoByName(currentDevice))
            return [currentDevice];
        const fallback = getDefaultDevice();
        return fallback ? [fallback] : [];
    }

    function adjustScreenBrightness(screen, step, direction, quietOsd = false) {
        if (!brightnessAvailable || !direction)
            return false;
        const targets = screenBrightnessTargets(screen);
        const lead = targets[0] ?? "";
        if (!lead)
            return false;
        const info = getCurrentDeviceInfoByName(lead);
        const minValue = brightnessMinimum(info);
        const maxValue = brightnessMaximum(info);
        const current = getDeviceBrightness(lead);
        const stepValue = effectiveStep(info, step, current, direction);
        const next = Math.max(minValue, Math.min(maxValue, current + direction * stepValue));

        if (lead !== currentDevice)
            setCurrentDevice(lead, false);
        lastIpcDevice = lead;
        lastIpcGroup = targets;
        if (next === current) {
            if (!quietOsd && !suppressOsd)
                brightnessChanged(true, targets);
            return true;
        }
        setGroupBrightness(next, targets, quietOsd);
        return true;
    }

    function getPreferredDevices() {
        return screenBrightnessTargets(CompositorService.getFocusedScreen());
    }

    function screenTargets(screen) {
        const pinned = screenPinnedDevices(screen);
        return pinned.length > 0 ? pinned : lastIpcTargets();
    }

    function screenShowsOsd(screen, deviceIds) {
        const pinned = screenPinnedDevices(screen);
        if (pinned.length === 0)
            return true;
        return (deviceIds || []).some(id => pinned.includes(id) || getCurrentDeviceInfoByName(id)?.class === "leds");
    }

    function screenLeadDevice(screen) {
        const pinned = screenPinnedDevices(screen);
        if (pinned.length > 0)
            return pinned[0];
        return lastIpcDevice === "" ? getDefaultDevice() : (lastIpcDevice || currentDevice);
    }

    function getCurrentDeviceInfo() {
        const deviceToUse = lastIpcDevice === "" ? getDefaultDevice() : (lastIpcDevice || currentDevice);
        if (!deviceToUse) {
            return null;
        }

        for (const device of devices) {
            if (device.id === deviceToUse) {
                return device;
            }
        }
        return null;
    }

    function isCurrentDeviceReady() {
        const deviceToUse = lastIpcDevice === "" ? getDefaultDevice() : (lastIpcDevice || currentDevice);
        return deviceToUse !== "";
    }

    function getCurrentDeviceInfoByName(deviceName) {
        if (!deviceName) {
            return null;
        }

        for (const device of devices) {
            if (device.id === deviceName) {
                return device;
            }
        }
        return null;
    }

    function getDeviceMax(deviceName) {
        return brightnessMaximum(getCurrentDeviceInfoByName(deviceName));
    }

    function brightnessMinimum(deviceInfo) {
        if (!deviceInfo || isExponentialForDevice(deviceInfo))
            return 1;
        return deviceMinFloor(deviceInfo);
    }

    function brightnessMaximum(deviceInfo) {
        if (!deviceInfo || isExponentialForDevice(deviceInfo))
            return 100;
        return deviceInfo.displayMax || 100;
    }

    function brightnessUnit(deviceInfo) {
        return usesRawScale(deviceInfo) ? "" : "%";
    }

    function effectiveStep(deviceInfo, step, currentLevel, direction) {
        const n = Number(step);
        const base = Number.isFinite(n) && n !== 0 ? Math.max(1, Math.round(Math.abs(n))) : 5;
        if (isDiscreteDevice(deviceInfo))
            return 1;
        if (!deviceInfo || usesRawScale(deviceInfo) || isExponentialForDevice(deviceInfo))
            return base;
        const rawMax = deviceInfo.max || 0;
        const min = deviceMinFloor(deviceInfo);
        const onMin = Math.max(1, min);
        if (rawMax <= onMin)
            return base;
        if (min === 0 && ((direction > 0 && currentLevel === 0) || (direction < 0 && currentLevel === 1)))
            return base;
        return Math.max(base, Math.ceil(99 / (rawMax - onMin)));
    }

    function getDevicePercent(deviceName) {
        brightnessVersion;
        if (!deviceName)
            return 50;
        const info = getCurrentDeviceInfoByName(deviceName);
        const val = getDeviceBrightness(deviceName);
        if (!info || !usesRawScale(info))
            return Math.max(0, Math.min(100, Math.round(val)));
        const min = brightnessMinimum(info);
        const max = brightnessMaximum(info);
        if (max <= min)
            return max > 0 && val >= max ? 100 : 0;
        if (min === 0 || info.class === "ddc")
            return Math.max(0, Math.min(100, Math.round((val / max) * 100)));
        return val <= min ? 1 : Math.max(1, Math.min(100, 1 + Math.round(((val - min) * 99) / (max - min))));
    }

    function deviceTail(device) {
        if (!device)
            return "";
        const raw = device.id || device.name || "";
        const cls = device.class || "";
        if (cls && raw.startsWith(cls + ":"))
            return raw.slice(cls.length + 1);
        return raw;
    }

    function deviceTitle(device) {
        if (!device)
            return "";
        const tail = deviceTail(device);
        switch (device.class || "") {
        case "software": {
            const screens = Quickshell.screens || [];
            const screen = screens.find(s => s.name === tail);
            if (!screen?.model)
                return tail;
            const duplicateModel = screens.filter(s => s.model === screen.model).length > 1;
            return duplicateModel ? screen.model + " (" + tail + ")" : screen.model;
        }
        case "backlight": {
            const backlights = (devices || []).filter(d => d.class === "backlight");
            const label = I18n.tr("Built-in display", "brightness device title for an internal laptop or tablet panel");
            return backlights.length > 1 && tail ? label + " (" + tail + ")" : label;
        }
        case "ddc": {
            const screens = Quickshell.screens || [];
            const externalScreens = screens.filter(s => !isInternalPanelName(s.name));
            const ddcDevices = (devices || []).filter(d => d.class === "ddc");
            if (externalScreens.length === 1 && ddcDevices.length === 1 && externalScreens[0].model) {
                const softwareCoversScreen = (devices || []).some(d => d.class === "software" && deviceTail(d) === externalScreens[0].name);
                if (!softwareCoversScreen)
                    return externalScreens[0].model;
            }
            return tail;
        }
        case "leds": {
            if (!tail.toLowerCase().includes("kbd"))
                return tail;
            const kbdDevices = (devices || []).filter(d => d.class === "leds" && deviceTail(d).toLowerCase().includes("kbd"));
            const label = I18n.tr("Keyboard backlight", "brightness device title for keyboard illumination");
            if (kbdDevices.length <= 1)
                return label;
            const sep = tail.indexOf("::");
            const prefix = sep > 0 ? tail.slice(0, sep) : "";
            if (!prefix)
                return label + " (" + tail + ")";
            const samePrefix = kbdDevices.filter(d => {
                const dt = deviceTail(d);
                const ds = dt.indexOf("::");
                return ds > 0 && dt.slice(0, ds) === prefix;
            }).length > 1;
            return label + " (" + (samePrefix ? tail : prefix) + ")";
        }
        default:
            return tail;
        }
    }

    function deviceClassLabel(device) {
        switch (device?.class || "") {
        case "backlight":
            return I18n.tr("Backlight device", "brightness device class label");
        case "ddc":
            return I18n.tr("DDC/CI monitor", "brightness device class label");
        case "leds":
            return I18n.tr("LED device", "brightness device class label");
        case "software":
            return I18n.tr("Software dimming", "brightness device class label, dimmed through the gamma ramp");
        default:
            return device?.class || "";
        }
    }

    function deviceDetail(device, title) {
        if (!device)
            return "";
        const resolvedTitle = title || deviceTitle(device);
        const tail = deviceTail(device);
        const classLabel = deviceClassLabel(device);
        switch (device.class || "") {
        case "software":
            if (tail && resolvedTitle !== tail && !resolvedTitle.includes("(" + tail + ")"))
                return tail + " · " + classLabel;
            return classLabel;
        case "backlight":
            if (tail && resolvedTitle !== tail && !resolvedTitle.includes("(" + tail + ")"))
                return tail + " · " + classLabel;
            return classLabel;
        case "ddc":
            if (tail && resolvedTitle !== tail)
                return tail + " · " + classLabel;
            return classLabel;
        case "leds":
            if (tail.toLowerCase().includes("kbd")) {
                const sep = tail.indexOf("::");
                const prefix = sep > 0 ? tail.slice(0, sep) : "";
                if (prefix && !resolvedTitle.includes("(" + prefix + ")") && !resolvedTitle.includes("(" + tail + ")"))
                    return prefix + " · " + classLabel;
            }
            return classLabel;
        default:
            return classLabel;
        }
    }

    function brightnessIconName(deviceInfo, level) {
        if (!deviceInfo)
            return "brightness_medium";
        switch (deviceInfo.class) {
        case "backlight":
        case "ddc":
        case "software":
            break;
        default:
            return deviceTail(deviceInfo).toLowerCase().includes("kbd") ? "keyboard" : "lightbulb";
        }
        if (level === undefined)
            return "brightness_medium";
        const min = brightnessMinimum(deviceInfo);
        const max = brightnessMaximum(deviceInfo);
        const ratio = isDiscreteDevice(deviceInfo) && max > min ? (level - min) / (max - min) : (max > 0 ? level / max : 0);
        if (ratio <= 0.33)
            return "brightness_low";
        return ratio <= 0.66 ? "brightness_medium" : "brightness_high";
    }

    function rescanDevices() {
        if (!DMSService.isConnected) {
            return;
        }

        DMSService.sendRequest("brightness.rescan", null, response => {
            if (response.error) {
                log.error("Failed to rescan brightness devices:", response.error);
            }
        });
    }

    function requestBrightnessState() {
        if (!DMSService.isConnected) {
            return;
        }

        DMSService.sendRequest("brightness.getState", null, response => {
            if (response.error) {
                log.error("Failed to request brightness state:", response.error);
                return;
            }
            if (response.result) {
                updateFromBrightnessState(response.result);
            }
        });
    }

    function updateDeviceBrightnessDisplay(deviceName) {
        brightnessVersion++;
        brightnessChanged();
    }

    Connections {
        target: SessionData

        function onBrightnessDisplayHintChanged(deviceName) {
            root.updateDeviceBrightnessDisplay(deviceName);
        }
    }

    Timer {
        id: osdSuppressTimer
        interval: Timing.hold
        running: true
        onTriggered: suppressOsd = false
    }

    Component.onCompleted: {
        deviceBrightnessUserSet = Object.assign({}, SessionData.brightnessUserSetValues);
        if (DMSService.isConnected) {
            requestBrightnessState();
        }
    }

    Timer {
        id: rescanTimer
        property var schedule: []
        property int attempt: 0
        repeat: false
        function run(intervals) {
            schedule = intervals;
            attempt = 0;
            interval = intervals[0];
            restart();
        }
        onTriggered: {
            rescanDevices();
            attempt++;
            if (attempt < schedule.length) {
                interval = schedule[attempt];
                restart();
                return;
            }
            osdSuppressTimer.restart();
        }
    }

    Connections {
        target: Quickshell

        function onScreensChanged() {
            suppressOsd = true;
            rescanTimer.run(Timing.brightnessHotplugRescanSchedule);
        }
    }

    Connections {
        target: DMSService

        function onConnectionStateChanged() {
            if (!DMSService.isConnected) {
                brightnessAvailable = false;
                return;
            }
            requestBrightnessState();
        }

        function onBrightnessStateUpdate(data) {
            updateFromBrightnessState(data);
        }

        function onBrightnessDeviceUpdate(device) {
            updateSingleDevice(device);
        }
    }

    Connections {
        target: SessionService

        function onSessionResumed() {
            suppressOsd = true;
            osdSuppressTimer.restart();
            rescanTimer.run(Timing.resumeRecoverySchedule);
        }
    }

    function ipcSet(percentage, device) {
        if (!brightnessAvailable)
            return "Brightness control not available";

        const value = parseInt(percentage);
        if (isNaN(value))
            return "Invalid brightness value: " + percentage;

        const targets = device ? [device] : getPreferredDevices();
        const actualDevice = targets[0];

        if (actualDevice && !devices.some(d => d.id === actualDevice))
            return "Device not found: " + actualDevice;

        const deviceInfo = actualDevice ? getCurrentDeviceInfoByName(actualDevice) : null;
        const minValue = brightnessMinimum(deviceInfo);
        const maxValue = brightnessMaximum(deviceInfo);
        const unit = brightnessUnit(deviceInfo);
        const clampedValue = Math.max(minValue, Math.min(maxValue, value));

        lastIpcDevice = actualDevice;
        if (actualDevice && actualDevice !== currentDevice)
            setCurrentDevice(actualDevice, false);

        setGroupBrightness(clampedValue, targets);

        return actualDevice ? "Brightness set to " + clampedValue + unit + " on " + actualDevice : "Brightness set to " + clampedValue + unit;
    }

    function ipcStep(step, device, direction) {
        if (!brightnessAvailable)
            return "Brightness control not available";

        const targets = device ? [device] : getPreferredDevices();
        const actualDevice = targets[0];

        if (actualDevice && !devices.some(d => d.id === actualDevice))
            return "Device not found: " + actualDevice;

        const parsed = parseInt(step || "5");
        if (isNaN(parsed) || parsed <= 0)
            return "Invalid step value: " + step;

        lastIpcDevice = actualDevice;
        if (actualDevice && actualDevice !== currentDevice)
            setCurrentDevice(actualDevice, false);

        const currentBrightness = getDeviceBrightness(actualDevice);
        const deviceInfo = getCurrentDeviceInfoByName(actualDevice);
        const stepValue = effectiveStep(deviceInfo, parsed, currentBrightness, direction);
        const unit = brightnessUnit(deviceInfo);
        const newBrightness = direction > 0 ? Math.min(brightnessMaximum(deviceInfo), currentBrightness + stepValue) : Math.max(brightnessMinimum(deviceInfo), currentBrightness - stepValue);

        setGroupBrightness(newBrightness, targets);

        return (direction > 0 ? "Brightness increased by " : "Brightness decreased by ") + stepValue + unit + (device ? " on " + actualDevice : "");
    }

    function ipcIncrement(step, device) {
        return ipcStep(step, device, 1);
    }

    function ipcDecrement(step, device) {
        return ipcStep(step, device, -1);
    }

    function ipcStatus() {
        if (!brightnessAvailable) {
            return "Brightness control not available";
        }

        const dev = lastIpcDevice === "" ? getDefaultDevice() : (lastIpcDevice || currentDevice);
        const level = dev ? getDeviceBrightness(dev) : 50;
        return "Device: " + (dev || currentDevice) + " - Brightness: " + level + brightnessUnit(getCurrentDeviceInfoByName(dev));
    }

    function ipcList() {
        if (!brightnessAvailable) {
            return "No brightness devices available";
        }

        let result = "Available devices:\n";
        for (const device of devices) {
            const isExp = isExponentialForDevice(device);
            result += device.id + " (" + device.class + ")" + (isExp ? " [exponential]" : "") + "\n";
        }
        return result;
    }

    function ipcEnableExponential(device) {
        const targetDevice = device || currentDevice;
        if (!targetDevice) {
            return "No device specified";
        }

        const deviceInfo = getCurrentDeviceInfoByName(targetDevice);
        if (!deviceInfo) {
            return "Device not found: " + targetDevice;
        }

        if (deviceInfo.class === "software") {
            return "Exponential mode is not supported for software device: " + targetDevice;
        }

        if (isDiscreteDevice(deviceInfo)) {
            return "Exponential mode is not supported for discrete device: " + targetDevice;
        }

        SessionData.setBrightnessExponential(targetDevice, true);
        return "Exponential mode enabled for " + targetDevice;
    }

    function ipcDisableExponential(device) {
        const targetDevice = device || currentDevice;
        if (!targetDevice) {
            return "No device specified";
        }

        if (!devices.some(d => d.id === targetDevice)) {
            return "Device not found: " + targetDevice;
        }

        SessionData.setBrightnessExponential(targetDevice, false);
        return "Exponential mode disabled for " + targetDevice;
    }

    function ipcToggleExponential(device) {
        const targetDevice = device || currentDevice;
        if (!targetDevice) {
            return "No device specified";
        }

        const deviceInfo = getCurrentDeviceInfoByName(targetDevice);
        if (!deviceInfo) {
            return "Device not found: " + targetDevice;
        }

        if (deviceInfo.class === "software") {
            return "Exponential mode is not supported for software device: " + targetDevice;
        }

        if (isDiscreteDevice(deviceInfo)) {
            return "Exponential mode is not supported for discrete device: " + targetDevice;
        }

        const currentState = SessionData.getBrightnessExponential(targetDevice);
        SessionData.setBrightnessExponential(targetDevice, !currentState);
        return "Exponential mode " + (!currentState ? "enabled" : "disabled") + " for " + targetDevice;
    }

    IpcHandler {
        function set(percentage: string, device: string): string {
            return root.ipcSet(percentage, device);
        }

        function increment(step: string, device: string): string {
            return root.ipcIncrement(step, device);
        }

        function decrement(step: string, device: string): string {
            return root.ipcDecrement(step, device);
        }

        function status(): string {
            return root.ipcStatus();
        }

        function list(): string {
            return root.ipcList();
        }

        function enableExponential(device: string): string {
            return root.ipcEnableExponential(device);
        }

        function disableExponential(device: string): string {
            return root.ipcDisableExponential(device);
        }

        function toggleExponential(device: string): string {
            return root.ipcToggleExponential(device);
        }

        target: "brightness"
    }
}
