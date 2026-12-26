.pragma library

var SYSTEM_EXACT_MOUNTS = {
    "/": true,
    "/boot": true,
    "/nix": true,
    "/snap": true,
    "/var": true,
    "/home": true,
    "/tmp": true,
    "/usr": true,
    "/opt": true,
    "/srv": true
};

var SYSTEM_PREFIX_MOUNTS = ["/boot/", "/nix/", "/snap/", "/var/"];
var REMOVABLE_BUSES = { usb: true, sdio: true, ieee1394: true, mmc: true };

function pad2(n) {
    return n < 10 ? "0" + n : String(n);
}

function unwrap(v) {
    var cur = v;
    while (cur && typeof cur === "object" && !Array.isArray(cur) && ("value" in cur) && Object.keys(cur).length <= 2) {
        cur = cur.value;
    }
    return cur;
}

function isSystemMount(mp) {
    if (SYSTEM_EXACT_MOUNTS[mp])
        return true;
    for (var i = 0; i < SYSTEM_PREFIX_MOUNTS.length; i++) {
        if (mp.indexOf(SYSTEM_PREFIX_MOUNTS[i]) === 0)
            return true;
    }
    return false;
}

// QML V4 JS lacks TextDecoder in .pragma library modules, so decode UTF-8 bytes directly.
function decodeUtf8Bytes(bytes) {
    var out = "";
    for (var i = 0; i < bytes.length; ) {
        var b0 = Number(bytes[i++]) & 0xff;
        if (b0 === 0)
            break;
        if (b0 < 0x80) {
            out += String.fromCharCode(b0);
        } else if (b0 < 0xe0 && i < bytes.length) {
            var b1 = Number(bytes[i++]) & 0x3f;
            out += String.fromCharCode(((b0 & 0x1f) << 6) | b1);
        } else if (b0 < 0xf0 && i + 1 < bytes.length) {
            var c1 = Number(bytes[i++]) & 0x3f;
            var c2 = Number(bytes[i++]) & 0x3f;
            out += String.fromCharCode(((b0 & 0x0f) << 12) | (c1 << 6) | c2);
        } else if (b0 < 0xf8 && i + 2 < bytes.length) {
            var d1 = Number(bytes[i++]) & 0x3f;
            var d2 = Number(bytes[i++]) & 0x3f;
            var d3 = Number(bytes[i++]) & 0x3f;
            var cp = ((b0 & 0x07) << 18) | (d1 << 12) | (d2 << 6) | d3;
            cp -= 0x10000;
            out += String.fromCharCode(0xd800 + (cp >> 10), 0xdc00 + (cp & 0x3ff));
        }
    }
    return out;
}

function mediaWheelAction(mode, deltaY, isTouchpad, accumulator, touchpadThreshold, wheelStep, playerState) {
    var acc = Number(accumulator) || 0;
    if (mode === "nothing" || !Number.isFinite(deltaY) || deltaY === 0 || (mode !== "volume" && mode !== "song" && mode !== "seek"))
        return { accepted: false, remainder: deltaY === 0 ? 0 : acc, action: "none", value: 0 };

    var tpThreshold = touchpadThreshold > 0 ? Number(touchpadThreshold) : 100;
    var step = wheelStep > 0 ? Number(wheelStep) : 5;
    var threshold = isTouchpad === true ? tpThreshold : 120;

    if (mode === "volume") {
        if (!playerState || !playerState.available || !playerState.volumeSupported)
            return { accepted: false, remainder: acc, action: "none", value: 0 };
        var volAcc = acc + deltaY;
        var volUnits = Math.floor(Math.abs(volAcc) / threshold);
        if (volUnits <= 0)
            return { accepted: true, remainder: volAcc, action: "none", value: 0 };
        var volSign = volAcc > 0 ? 1 : -1;
        var stepPct = (isTouchpad === true ? 1 : step) * volUnits;
        var currentPct = (Number(playerState.volume) || 0) * 100;
        var nextVol = Math.max(0, Math.min(100, currentPct + volSign * stepPct)) / 100;
        return { accepted: true, remainder: volAcc - volSign * volUnits * threshold, action: "volume", value: nextVol };
    }

    if (mode === "song") {
        if (!playerState || !playerState.available)
            return { accepted: false, remainder: acc, action: "none", value: 0 };
        var songAcc = acc + deltaY;
        var songUnits = Math.floor(Math.abs(songAcc) / threshold);
        if (songUnits <= 0)
            return { accepted: true, remainder: songAcc, action: "none", value: 0 };
        var songSign = songAcc > 0 ? 1 : -1;
        return { accepted: true, remainder: 0, action: songSign > 0 ? "previous" : "next", value: 0 };
    }

    if (!playerState || !playerState.available || !playerState.canSeek || !(playerState.length > 0))
        return { accepted: false, remainder: acc, action: "none", value: 0 };
    var seekAcc = acc + deltaY;
    var seekUnits = Math.floor(Math.abs(seekAcc) / threshold);
    if (seekUnits <= 0)
        return { accepted: true, remainder: seekAcc, action: "none", value: 0 };
    var seekSign = seekAcc > 0 ? 1 : -1;
    var maxPos = Math.max(0.1, Number(playerState.length) - 1);
    var nextPos = Math.max(0.1, Math.min(maxPos, (Number(playerState.position) || 0) + seekSign * 5 * seekUnits));
    return { accepted: true, remainder: seekAcc - seekSign * seekUnits * threshold, action: "seek", value: nextPos };
}

function normalizeBatteryPercent(batteryAvailable, battery) {
    if (!batteryAvailable || !Number.isFinite(battery) || !(battery > 0))
        return -1;
    var pct = battery <= 1 ? Math.round(battery * 100) : Math.min(100, Math.round(battery));
    return pct > 0 ? pct : -1;
}

function diffBluetoothAudioDevices(previousMap, devices) {
    var nextMap = {};
    var list = Array.isArray(devices) ? devices : [];
    for (var i = 0; i < list.length; i++) {
        var dev = list[i];
        if (!dev || !dev.isAudio)
            continue;
        var addr = String(dev.address || "").trim().toUpperCase();
        if (!addr)
            continue;
        nextMap[addr] = {
            connected: Boolean(dev.connected),
            name: String(dev.name || dev.alias || dev.address).trim(),
            batteryPct: normalizeBatteryPercent(Boolean(dev.batteryAvailable), Number(dev.battery))
        };
    }

    if (previousMap === null || previousMap === undefined)
        return { nextMap: nextMap, event: null };

    var nextKeys = Object.keys(nextMap);
    for (var j = 0; j < nextKeys.length; j++) {
        var key = nextKeys[j];
        var curr = nextMap[key];
        var prev = previousMap[key];
        var prevConnected = Boolean(prev && prev.connected);
        var prevBattery = prev ? prev.batteryPct : -1;
        if (curr.connected !== prevConnected || (curr.connected && prevConnected && prevBattery < 0 && curr.batteryPct > 0)) {
            return {
                nextMap: nextMap,
                event: {
                    connected: curr.connected,
                    address: key,
                    name: curr.name,
                    batteryPct: curr.batteryPct
                }
            };
        }
    }

    var prevKeys = Object.keys(previousMap);
    for (var k = 0; k < prevKeys.length; k++) {
        var pKey = prevKeys[k];
        if (!nextMap[pKey] && previousMap[pKey] && previousMap[pKey].connected === true) {
            return {
                nextMap: nextMap,
                event: {
                    connected: false,
                    address: pKey,
                    name: previousMap[pKey].name || pKey,
                    batteryPct: -1
                }
            };
        }
    }

    return { nextMap: nextMap, event: null };
}

function formatBluetoothDisplay(connectedLabel, disconnectedLabel, connected, batteryPct) {
    if (!connected)
        return disconnectedLabel;
    return batteryPct > 0 ? connectedLabel + " · " + batteryPct + "%" : connectedLabel;
}

function shouldPulseLowBattery(wasLowDischarging, batteryAvailable, isLowBattery, isCharging) {
    var active = Boolean(batteryAvailable && isLowBattery && !isCharging);
    return { active: active, pulse: !wasLowDischarging && active };
}

function diffPrivacyActivation(previousState, currentState) {
    var nextState = {
        mic: Boolean(currentState && currentState.mic),
        camera: Boolean(currentState && currentState.camera)
    };
    if (previousState === null || previousState === undefined)
        return { nextState: nextState, activated: "" };
    var activated = (!previousState.camera && nextState.camera)
        ? "camera"
        : ((!previousState.mic && nextState.mic) ? "mic" : "");
    return { nextState: nextState, activated: activated };
}

function decodeMountPoints(rawPoints) {
    var list = rawPoints && typeof rawPoints === "object" && !Array.isArray(rawPoints) && ("value" in rawPoints)
        ? rawPoints.value
        : rawPoints;
    if (!Array.isArray(list))
        return [];
    var out = [];
    for (var i = 0; i < list.length; i++) {
        var item = unwrap(list[i]);
        var mp = "";
        if (typeof item === "string")
            mp = item.replace(/\0+$/g, "");
        else if (Array.isArray(item))
            mp = decodeUtf8Bytes(item);
        if (mp)
            out.push(mp);
    }
    return out;
}

function driveActivityId(objectPath) {
    var raw = String(objectPath || "").trim();
    raw = raw.replace(/^\/org\/freedesktop\/UDisks2\//, "").replace(/^\/+/, "");
    var sanitized = raw.replace(/[^a-zA-Z0-9_.:-]/g, "_").replace(/^_+|_+$/g, "");
    if (!sanitized)
        sanitized = "usb-device";
    if (sanitized.length > 64) {
        var h = 5381;
        for (var i = 0; i < raw.length; i++)
            h = (((h << 5) + h) + raw.charCodeAt(i)) >>> 0;
        var suffix = h.toString(16);
        while (suffix.length < 8)
            suffix = "0" + suffix;
        sanitized = sanitized.slice(0, 55) + "-" + suffix;
    }
    return sanitized;
}

function fileUrlForPath(mountPoint) {
    if (!mountPoint || typeof mountPoint !== "string" || mountPoint[0] !== "/")
        return "";
    var segments = mountPoint.split("/");
    var encoded = [];
    for (var i = 0; i < segments.length; i++)
        encoded.push(encodeURIComponent(segments[i]));
    return "file://" + encoded.join("/");
}

function extractRemovableMounts(managedObjects) {
    var root = unwrap(managedObjects);
    var nextMap = {};
    if (!root || typeof root !== "object" || Array.isArray(root))
        return nextMap;

    var paths = Object.keys(root);
    for (var i = 0; i < paths.length; i++) {
        var objPath = paths[i];
        var ifaces = unwrap(root[objPath]);
        if (!ifaces || typeof ifaces !== "object")
            continue;
        var fs = unwrap(ifaces["org.freedesktop.UDisks2.Filesystem"]);
        var block = unwrap(ifaces["org.freedesktop.UDisks2.Block"]);
        if (!fs || !block)
            continue;
        if (unwrap(block.HintIgnore) === true || unwrap(block.HintSystem) === true)
            continue;

        var mounts = decodeMountPoints(fs.MountPoints);
        var mountPoint = "";
        for (var m = 0; m < mounts.length; m++) {
            var candidate = mounts[m];
            if (isSystemMount(candidate))
                continue;
            if (!mountPoint || candidate.length < mountPoint.length)
                mountPoint = candidate;
        }
        if (!mountPoint)
            continue;

        var drivePath = String(unwrap(block.Drive) || "");
        if (!drivePath || drivePath === "/") {
            var backingPath = String(unwrap(block.CryptoBackingDevice) || "");
            var backingObj = backingPath ? unwrap(root[backingPath]) : null;
            var backingBlock = backingObj ? unwrap(backingObj["org.freedesktop.UDisks2.Block"]) : null;
            drivePath = backingBlock ? String(unwrap(backingBlock.Drive) || "") : "";
        }
        if (!drivePath || drivePath === "/")
            continue;

        var driveObj = unwrap(root[drivePath]);
        var driveProps = driveObj ? unwrap(driveObj["org.freedesktop.UDisks2.Drive"]) : null;
        if (!driveProps)
            continue;

        var bus = String(unwrap(driveProps.ConnectionBus) || "").toLowerCase();
        var isRemovable = unwrap(driveProps.Removable) === true
            || unwrap(driveProps.Ejectable) === true
            || unwrap(driveProps.MediaRemovable) === true
            || Boolean(REMOVABLE_BUSES[bus]);
        if (!isRemovable)
            continue;

        var parts = mountPoint.split("/");
        var baseName = "";
        for (var p = parts.length - 1; p >= 0; p--) {
            if (parts[p]) {
                baseName = parts[p];
                break;
            }
        }
        var label = String(unwrap(block.IdLabel) || "").trim()
            || String(unwrap(driveProps.Model) || "").trim()
            || baseName
            || "USB";
        var blockSize = unwrap(block.Size);
        var driveSize = unwrap(driveProps.Size);
        var size = Number(blockSize !== undefined && blockSize !== null ? blockSize : (driveSize !== undefined && driveSize !== null ? driveSize : 0)) || 0;

        nextMap[objPath] = {
            path: objPath,
            activityId: driveActivityId(objPath),
            mountPoint: mountPoint,
            label: label,
            size: size
        };
    }
    return nextMap;
}

function diffRemovableMounts(previousMap, currentMap) {
    var curr = currentMap || {};
    if (previousMap === null || previousMap === undefined)
        return { nextMap: curr, added: [], removed: [] };

    var addedPaths = Object.keys(curr).filter(function (p) { return !previousMap[p]; }).sort();
    var added = addedPaths.map(function (p) { return curr[p]; });
    var removed = Object.keys(previousMap).filter(function (p) { return !curr[p]; }).sort();
    return { nextMap: curr, added: added, removed: removed };
}

function formatCountdown(totalSeconds) {
    var s = Math.max(0, Math.ceil(Number(totalSeconds) || 0));
    var hrs = Math.floor(s / 3600);
    var mins = Math.floor((s % 3600) / 60);
    var secs = s % 60;
    return hrs > 0 ? hrs + ":" + pad2(mins) + ":" + pad2(secs) : pad2(mins) + ":" + pad2(secs);
}

function recordingPayload(elapsedSeconds, announce, titleLabel, stopLabel) {
    var clock = formatCountdown(elapsedSeconds);
    var prefix = String(titleLabel || "REC").trim();
    return {
        category: "media",
        position: "right",
        persistent: true,
        announce: announce === true,
        compact: "label",
        stableCompact: "label",
        icon: "screen_record",
        title: prefix + " " + clock,
        subtitle: clock,
        severity: "error",
        background: "error",
        clickActivity: "live",
        actions: [{ id: "stop", label: String(stopLabel || "Stop"), role: "primary" }]
    };
}

function timerPayload(timer, announce, labels) {
    var t = timer || {};
    var l = labels || {};
    var titleFallback = String(l.fallbackTitle || "Timer");
    var labelText = String(t.label || "").trim() || titleFallback;

    if (t.completed === true || !(Number(t.remainingSeconds) > 0)) {
        return {
            category: "session",
            position: "right",
            persistent: false,
            announce: true,
            compact: "label",
            stableCompact: "label",
            icon: "alarm_on",
            iconAnimation: "wiggle",
            progress: 0,
            title: labelText,
            subtitle: String(l.completedText || "Completed"),
            actions: [{ id: "dismiss", label: String(l.dismissText || "Dismiss") }]
        };
    }

    var total = Number(t.totalSeconds) || 0;
    var rem = Number(t.remainingSeconds) || 0;
    var progress = total > 0 ? Math.max(0, Math.min(1, rem / total)) : 0;
    var clock = formatCountdown(rem);
    return {
        category: "session",
        position: "right",
        persistent: true,
        announce: announce === true,
        compact: "label",
        stableCompact: "label",
        icon: "timer",
        progress: progress,
        title: clock,
        subtitle: labelText,
        actions: [
            { id: "add60", label: String(l.addMinuteText || "+1m"), role: "primary" },
            { id: "cancel", label: String(l.stopText || "Stop") }
        ]
    };
}

function shouldUseInlineVolumeWing(style, state) {
    var s = state || {};
    if (style !== "bar" && style !== "ring")
        return false;
    return s.activitiesEnabled === true
        && (s.slotLimit === undefined || Number(s.slotLimit) > 0)
        && s.dotMode !== true
        && s.expanded !== true
        && s.activeActivity !== "volume"
        && s.activeActivity !== "mediavolume"
        && (s.activeActivity === "home" || s.activeActivity === "media" || s.activeActivity === "mediaplayback")
        && s.mediaAvailable === true
        && (s.mediaPlaying === true || s.activeActivity === "media");
}

function volumeWingPayload(style, info) {
    var d = info || {};
    var source = style === "ring" ? "volumepeek-ring" : "volumepeek-bar";
    var ttl = Math.max(500, Math.round(Number(d.ttl) || 2200));
    var ratio = Math.max(0, Math.min(1, Number(d.ratio) || 0));
    return {
        source: source,
        payload: {
            category: "hardware",
            priorityClass: "high",
            priority: 75,
            position: "right",
            persistent: true,
            announce: false,
            ttl: ttl,
            compact: "label",
            stableCompact: "label",
            icon: String(d.icon || "volume_up"),
            title: String(d.title || "0%"),
            progress: ratio,
            screen: String(d.screen || ""),
            barId: String(d.barId || ""),
            clickAction: "expand"
        }
    };
}
