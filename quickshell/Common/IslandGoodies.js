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

function recordingPayload(elapsedSeconds, announce, titleLabel, hideLabel, detail) {
    var clock = formatCountdown(elapsedSeconds);
    var prefix = String(titleLabel || "REC").trim();
    var out = {
        category: "media",
        position: "right",
        persistent: true,
        announce: announce === true,
        compact: "label",
        stableCompact: "label",
        icon: "screen_record",
        title: clock,
        subtitle: prefix,
        severity: "error",
        background: "error",
        clickActivity: "live",
        actions: [{ id: "stop", label: String(hideLabel || "Hide"), role: "primary" }]
    };
    if (detail)
        out.status = String(detail);
    return out;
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
        && s.activeActivity !== "notification";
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

function clampRadius(value, maxRadius) {
    var r = Number(value) || 0;
    return r <= 0 ? 0 : Math.min(r, Math.max(0, maxRadius));
}

function canDetachPods(state) {
    var s = state || {};
    return s.slotStyle !== "inline"
        && s.dotMode !== true
        && s.popupMode !== true
        && s.embedded !== true
        && s.freeMode !== true
        && s.notchWraps !== true;
}

function layoutDetachedPods(mainStart, mainSize, leadSizes, trailSizes, mainGap, podSpacing, minBound, maxBound) {
    var start = Number(mainStart) || 0;
    var size = Math.max(0, Number(mainSize) || 0);
    var end = start + size;
    var gap = Math.max(0, Number(mainGap) || 0);
    var step = Math.max(0, Number(podSpacing) || 0);
    var lo = isFinite(Number(minBound)) ? Number(minBound) : -Infinity;
    var hi = isFinite(Number(maxBound)) ? Number(maxBound) : Infinity;

    var leads = Array.isArray(leadSizes) ? leadSizes : [];
    var trails = Array.isArray(trailSizes) ? trailSizes : [];
    var leadPositions = new Array(leads.length);
    var leadTucked = new Array(leads.length);
    var trailPositions = new Array(trails.length);
    var trailTucked = new Array(trails.length);

    var cursor = start - gap;
    for (var i = leads.length - 1; i >= 0; i--) {
        var lw = Math.max(0, Number(leads[i]) || 0);
        cursor -= lw;
        leadPositions[i] = cursor;
        leadTucked[i] = start;
        cursor -= step;
    }
    if (leads.length > 0 && leadPositions[0] < lo) {
        var shiftRight = lo - leadPositions[0];
        for (var j = 0; j < leads.length; j++)
            leadPositions[j] += shiftRight;
    }

    cursor = end + gap;
    for (var k = 0; k < trails.length; k++) {
        var tw = Math.max(0, Number(trails[k]) || 0);
        trailPositions[k] = cursor;
        trailTucked[k] = end - tw;
        cursor += tw + step;
    }
    if (trails.length > 0) {
        var lastIdx = trails.length - 1;
        var lastEnd = trailPositions[lastIdx] + Math.max(0, Number(trails[lastIdx]) || 0);
        if (lastEnd > hi) {
            var shiftLeft = lastEnd - hi;
            for (var m = 0; m < trails.length; m++)
                trailPositions[m] -= shiftLeft;
        }
    }

    var clusterStart = start;
    var clusterEnd = end;
    if (leads.length > 0)
        clusterStart = Math.min(clusterStart, leadPositions[0]);
    if (trails.length > 0) {
        var tLast = trails.length - 1;
        clusterEnd = Math.max(clusterEnd, trailPositions[tLast] + Math.max(0, Number(trails[tLast]) || 0));
    }

    return {
        leadPositions: leadPositions,
        leadTucked: leadTucked,
        trailPositions: trailPositions,
        trailTucked: trailTucked,
        clusterStart: clusterStart,
        clusterEnd: clusterEnd
    };
}

function compactCrossForActivity(activityId, baseThickness, isVertical, dotMode, volumeReplaceStyle, embedded) {
    var base = Math.max(24, Number(baseThickness) || 38);
    if (isVertical === true || dotMode === true || embedded === true)
        return base;
    switch (activityId) {
    case "mediaplayback":
        return Math.max(base + 20, 58);
    case "volume":
    case "mediavolume":
        return volumeReplaceStyle === "compact" ? base : Math.max(base + 14, 52);
    case "brightness":
    case "mic":
    case "notification":
    case "live":
        return Math.max(base + 14, 52);
    case "bluetooth":
    case "charging":
    case "lowbattery":
    case "privacy":
    case "audiooutput":
    case "powerprofile":
    case "dnd":
    case "airplanemode":
    case "idleinhibitor":
    case "breakreminder":
        return Math.max(base + 10, 48);
    case "capslock":
    case "numlock":
    case "touchpad":
    case "keyboardlayout":
    case "inputmethod":
        return Math.max(base + 6, 44);
    default:
        return base;
    }
}

function usesInlineSystemLevel(activityId, hudHeight, inlineThreshold, isVertical, notchGap, volumeReplaceStyle) {
    if (isVertical === true || (Number(notchGap) || 0) > 0)
        return false;
    if (Number(hudHeight) < Number(inlineThreshold))
        return true;
    return (activityId === "volume" || activityId === "mediavolume") && volumeReplaceStyle === "compact";
}

function canExpandSystemActivity(activityId) {
    switch (activityId) {
    case "breakreminder":
    case "capslock":
    case "numlock":
    case "touchpad":
    case "keyboardlayout":
    case "inputmethod":
        return false;
    default:
        return Boolean(activityId);
    }
}

function privacyPodPayload(micActive, micMuted, cameraActive, labels) {
    var mic = micActive === true;
    var cam = cameraActive === true;
    if (!mic && !cam)
        return null;
    var muted = micMuted === true;
    var l = labels || {};
    var actionMuted = typeof l.actionMuted === "boolean" ? l.actionMuted : muted;
    var title;
    if (cam && mic)
        title = muted ? String(l.bothMutedTitle || (String(l.cameraTitle || "Camera") + " · " + String(l.mutedTitle || "Muted"))) : String(l.bothTitle || "Camera · Mic");
    else if (cam)
        title = String(l.cameraTitle || "Camera");
    else
        title = muted ? String(l.mutedTitle || "Muted") : String(l.micTitle || "Microphone");

    return {
        category: "hardware",
        position: "right",
        persistent: true,
        announce: false,
        compact: "label",
        stableCompact: "label",
        priorityClass: "urgent",
        priority: 88,
        severity: cam ? "error" : "warning",
        background: cam ? "error" : "warning",
        icon: cam ? "camera_video" : (muted ? "mic_off" : "mic"),
        title: title,
        subtitle: mic && muted ? String(l.mutedTitle || "Muted") : String(l.activeText || "Active"),
        clickActivity: "live",
        actions: mic ? [{ id: "toggle-mute", label: actionMuted ? String(l.unmuteText || "Unmute") : String(l.muteText || "Mute"), role: "primary" }] : []
    };
}

function notchContourSegments(edge, width, height, flareX, flareY, tlR, trR, blR, brR) {
    var w = Math.max(0, Number(width) || 0);
    var h = Math.max(0, Number(height) || 0);
    if (w <= 0 || h <= 0)
        return { xOffset: 0, yOffset: 0, boxWidth: 0, boxHeight: 0, startX: 0, startY: 0, segments: [] };
    var fx = Math.max(0, Number(flareX) || 0);
    var fy = Math.max(0, Number(flareY) || 0);
    var maxR = Math.min(w / 2, h / 2);
    var tl = clampRadius(tlR, maxR);
    var tr = clampRadius(trR, maxR);
    var bl = clampRadius(blR, maxR);
    var br = clampRadius(brR, maxR);
    var s = [];

    if (edge === "bottom") {
        var bLx = fx;
        var bRx = fx + w;
        var bFlareY = Math.min(fy, Math.max(0, h - Math.max(tl, tr)));
        var bHasFlare = fx > 0 && bFlareY > 0;
        var bSx = bHasFlare ? 0 : bLx;
        if (bHasFlare)
            s.push({ type: "arc", x: bLx, y: h - bFlareY, rx: fx, ry: bFlareY, ccw: true });
        s.push({ type: "line", x: bLx, y: Math.min(h - bFlareY, tl) });
        if (tl > 0)
            s.push({ type: "arc", x: bLx + tl, y: 0, rx: tl, ry: tl, ccw: false });
        s.push({ type: "line", x: bRx - tr, y: 0 });
        if (tr > 0)
            s.push({ type: "arc", x: bRx, y: Math.min(h - bFlareY, tr), rx: tr, ry: tr, ccw: false });
        s.push({ type: "line", x: bRx, y: h - bFlareY });
        if (bHasFlare)
            s.push({ type: "arc", x: bRx + fx, y: h, rx: fx, ry: bFlareY, ccw: true });
        return { xOffset: -fx, yOffset: 0, boxWidth: w + fx * 2, boxHeight: h, startX: bSx, startY: h, segments: s };
    }

    if (edge === "left") {
        var lTy = fy;
        var lBy = fy + h;
        var lFlareX = Math.min(fx, Math.max(0, w - Math.max(tr, br)));
        var lHasFlare = lFlareX > 0 && fy > 0;
        var lSy = lHasFlare ? 0 : lTy;
        if (lHasFlare)
            s.push({ type: "arc", x: lFlareX, y: lTy, rx: lFlareX, ry: fy, ccw: true });
        s.push({ type: "line", x: Math.max(lFlareX, w - tr), y: lTy });
        if (tr > 0)
            s.push({ type: "arc", x: w, y: lTy + tr, rx: tr, ry: tr, ccw: false });
        s.push({ type: "line", x: w, y: lBy - br });
        if (br > 0)
            s.push({ type: "arc", x: Math.max(lFlareX, w - br), y: lBy, rx: br, ry: br, ccw: false });
        s.push({ type: "line", x: lFlareX, y: lBy });
        if (lHasFlare)
            s.push({ type: "arc", x: 0, y: lBy + fy, rx: lFlareX, ry: fy, ccw: true });
        return { xOffset: 0, yOffset: -fy, boxWidth: w, boxHeight: h + fy * 2, startX: 0, startY: lSy, segments: s };
    }

    if (edge === "right") {
        var rTy = fy;
        var rBy = fy + h;
        var rFlareX = Math.min(fx, Math.max(0, w - Math.max(tl, bl)));
        var rHasFlare = rFlareX > 0 && fy > 0;
        var rSy = rHasFlare ? 0 : rTy;
        if (rHasFlare)
            s.push({ type: "arc", x: w - rFlareX, y: rTy, rx: rFlareX, ry: fy, ccw: false });
        s.push({ type: "line", x: Math.min(w - rFlareX, tl), y: rTy });
        if (tl > 0)
            s.push({ type: "arc", x: 0, y: rTy + tl, rx: tl, ry: tl, ccw: true });
        s.push({ type: "line", x: 0, y: rBy - bl });
        if (bl > 0)
            s.push({ type: "arc", x: Math.min(w - rFlareX, bl), y: rBy, rx: bl, ry: bl, ccw: true });
        s.push({ type: "line", x: w - rFlareX, y: rBy });
        if (rHasFlare)
            s.push({ type: "arc", x: w, y: rBy + fy, rx: rFlareX, ry: fy, ccw: false });
        return { xOffset: 0, yOffset: -fy, boxWidth: w, boxHeight: h + fy * 2, startX: w, startY: rSy, segments: s };
    }

    var tLx = fx;
    var tRx = fx + w;
    var tFlareY = Math.min(fy, Math.max(0, h - Math.max(bl, br)));
    var tHasFlare = fx > 0 && tFlareY > 0;
    var tSx = tHasFlare ? 0 : tLx;
    if (tHasFlare)
        s.push({ type: "arc", x: tLx, y: tFlareY, rx: fx, ry: tFlareY, ccw: false });
    s.push({ type: "line", x: tLx, y: Math.max(tFlareY, h - bl) });
    if (bl > 0)
        s.push({ type: "arc", x: tLx + bl, y: h, rx: bl, ry: bl, ccw: true });
    s.push({ type: "line", x: tRx - br, y: h });
    if (br > 0)
        s.push({ type: "arc", x: tRx, y: Math.max(tFlareY, h - br), rx: br, ry: br, ccw: true });
    s.push({ type: "line", x: tRx, y: tFlareY });
    if (tHasFlare)
        s.push({ type: "arc", x: tRx + fx, y: 0, rx: fx, ry: tFlareY, ccw: false });
    return { xOffset: -fx, yOffset: 0, boxWidth: w + fx * 2, boxHeight: h, startX: tSx, startY: 0, segments: s };
}

function asymmetricCrossfade(t) {
    var p = Math.max(0, Math.min(1, Number(t) || 0));
    var outOpacity = p >= 0.35 ? 0 : 1 - (p / 0.35);
    var inOpacity = p <= 0.25 ? 0 : (p - 0.25) / 0.75;
    return { outOpacity: outOpacity, inOpacity: inOpacity };
}

function detachedPodOffset(isTrail, currentAlong, currentAlongSize, targetAlong, targetAlongSize) {
    if (isTrail)
        return (Number(currentAlong) + Number(currentAlongSize)) - (Number(targetAlong) + Number(targetAlongSize));
    return Number(currentAlong) - Number(targetAlong);
}

function pocketKindForSystem(activityId) {
    switch (activityId) {
    case "volume":
    case "mediavolume":
    case "audiooutput":
        return "audioOutput";
    case "mic":
    case "privacy":
        return "audioInput";
    case "brightness":
        return "brightness";
    case "charging":
    case "lowbattery":
    case "powerprofile":
        return "battery";
    case "bluetooth":
    case "airplanemode":
        return "connectivity";
    case "dnd":
        return "dnd";
    case "idleinhibitor":
        return "idleInhibitor";
    case "mediaplayback":
        return "media";
    default:
        return "";
    }
}

function pocketKindForDashActivity(activityId, mediaAvailable) {
    switch (activityId) {
    case "weather":
        return "weather";
    case "media":
        return mediaAvailable === true ? "media" : "home";
    case "notificationcenter":
        return "notifications";
    case "home":
    case "":
        return "home";
    default:
        return "";
    }
}

function pocketKindForEntry(entry) {
    var src = entry && entry.source ? String(entry.source) : "";
    if (src === "volumepeek-bar" || src === "volumepeek-ring")
        return "audioOutput";
    if (src === "privacy")
        return "audioInput";
    if (src === "vpn")
        return "connectivity";
    if (!src)
        return "";
    return "live";
}

function parseLrcCues(lrcText) {
    var text = String(lrcText || "");
    if (!text)
        return [];
    var lines = text.split(/\r?\n/);
    var tagRe = /\[(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?\]/g;
    var cues = [];
    for (var i = 0; i < lines.length; i++) {
        var line = lines[i];
        tagRe.lastIndex = 0;
        var match;
        var times = [];
        var lastEnd = 0;
        while ((match = tagRe.exec(line)) !== null) {
            var mins = Number(match[1]);
            var secs = Number(match[2]);
            var fracRaw = match[3] || "";
            var frac = fracRaw ? Number(fracRaw) / Math.pow(10, fracRaw.length) : 0;
            times.push(mins * 60 + secs + frac);
            lastEnd = tagRe.lastIndex;
        }
        if (times.length === 0)
            continue;
        var lyric = line.slice(lastEnd).trim();
        for (var j = 0; j < times.length; j++)
            cues.push({ t: times[j], text: lyric });
    }
    if (cues.length === 0)
        return [];
    cues.sort(function (a, b) { return a.t - b.t; });
    return cues;
}

function activeLrcLine(lrcText, positionSeconds) {
    var cues = parseLrcCues(lrcText);
    if (cues.length === 0)
        return "";
    var pos = Math.max(0, Number(positionSeconds) || 0);
    var active = "";
    for (var k = 0; k < cues.length; k++) {
        if (cues[k].t > pos)
            break;
        active = cues[k].text;
    }
    return active;
}

function lyricTripletFromCues(cues, positionSeconds) {
    if (!Array.isArray(cues) || cues.length === 0)
        return null;
    var hasText = false;
    for (var i = 0; i < cues.length; i++) {
        if (String(cues[i] && cues[i].text || "").trim().length > 0) {
            hasText = true;
            break;
        }
    }
    if (!hasText)
        return null;
    function prevNonEmpty(fromIdx) {
        for (var p = fromIdx; p >= 0; p--) {
            var pt = String(cues[p] && cues[p].text || "").trim();
            if (pt.length > 0)
                return { text: pt, t: Number(cues[p].t) || 0, index: p, lineIndex: -1, isBreak: false, hasWords: false };
        }
        return null;
    }
    function nextNonEmpty(fromIdx) {
        for (var n = Math.max(0, fromIdx); n < cues.length; n++) {
            var nt = String(cues[n] && cues[n].text || "").trim();
            if (nt.length > 0)
                return { text: nt, t: Number(cues[n].t) || 0, index: n, lineIndex: -1, isBreak: false, hasWords: false };
        }
        return null;
    }
    var pos = Math.max(0, Number(positionSeconds) || 0);
    var idx = -1;
    for (var k = 0; k < cues.length; k++) {
        if ((Number(cues[k].t) || 0) > pos)
            break;
        idx = k;
    }
    if (idx < 0) {
        return {
            prev: null,
            current: { text: "· · ·", t: 0, index: -1, lineIndex: -1, isBreak: true, hasWords: false },
            next: nextNonEmpty(0)
        };
    }
    var currentText = String(cues[idx] && cues[idx].text || "").trim();
    if (!currentText) {
        return {
            prev: prevNonEmpty(idx - 1),
            current: { text: "· · ·", t: Number(cues[idx].t) || 0, index: idx, lineIndex: -1, isBreak: true, hasWords: false },
            next: nextNonEmpty(idx + 1)
        };
    }
    return {
        prev: prevNonEmpty(idx - 1),
        current: { text: currentText, t: Number(cues[idx].t) || 0, index: idx, lineIndex: -1, isBreak: false, hasWords: false },
        next: nextNonEmpty(idx + 1)
    };
}

function lyricTripletFromControllerLines(lines, activeIndex) {
    if (!Array.isArray(lines) || lines.length === 0)
        return null;
    var extracted = [];
    var hasText = false;
    for (var i = 0; i < lines.length; i++) {
        var line = lines[i];
        var parts = Array.isArray(line && line.parts) ? line.parts : [];
        var primary = [];
        for (var p = 0; p < parts.length; p++) {
            if (parts[p] && !parts[p].background)
                primary.push(parts[p]);
        }
        if (primary.length === 0)
            primary = parts;
        var chunks = [];
        var hasWords = false;
        for (var q = 0; q < primary.length; q++) {
            var part = primary[q];
            if (!part)
                continue;
            var chunk = String(part.x || "").replace(/\s*\n\s*/g, " ").trim();
            if (chunk.length > 0)
                chunks.push(chunk);
            if (Array.isArray(part.w) && part.w.length > 0)
                hasWords = true;
        }
        var joined = chunks.join(" ");
        if (joined.length > 0)
            hasText = true;
        extracted.push({ text: joined, t: Number(line && line.t) || 0, lineIndex: i, isBreak: false, hasWords: hasWords });
    }
    if (!hasText)
        return null;
    var idx = Number(activeIndex);
    if (!isFinite(idx))
        idx = -1;
    var prev = null;
    for (var a = Math.min(idx - 1, extracted.length - 1); a >= 0; a--) {
        if (extracted[a].text.length > 0) {
            prev = extracted[a];
            break;
        }
    }
    var next = null;
    for (var b = Math.max(0, idx + 1); b < extracted.length; b++) {
        if (extracted[b].text.length > 0) {
            next = extracted[b];
            break;
        }
    }
    var current;
    if (idx >= 0 && idx < extracted.length && extracted[idx].text.length > 0)
        current = extracted[idx];
    else
        current = { text: "· · ·", t: idx >= 0 && idx < extracted.length ? extracted[idx].t : 0, lineIndex: -1, isBreak: true, hasWords: false };
    return { prev: prev, current: current, next: next };
}

var SHELF_MAX_ITEMS = 8;

function _trimTrailingUrlPunct(url) {
    return String(url || "").replace(/[.,;:!?)\]]+$/, "");
}

function extractMeetingUrl(event) {
    if (!event || typeof event !== "object")
        return "";
    var directUrl = String(event.url || "").trim();
    if (/^https:\/\/[^\s<>"]+/i.test(directUrl)) {
        var directMatch = directUrl.match(/^https:\/\/[^\s<>"]+/i);
        if (directMatch)
            return _trimTrailingUrlPunct(directMatch[0]);
    }
    var hostRe = /https:\/\/(?:[a-z0-9-]+\.)?(?:meet\.google\.com|zoom\.us|teams\.microsoft\.com|teams\.live\.com|meet\.jit\.si|webex\.com|whereby\.com)(?:\/[^\s<>")\]]*)?/i;
    var fields = [event.location, event.description];
    for (var i = 0; i < fields.length; i++) {
        var value = String(fields[i] || "");
        var match = value.match(hostRe);
        if (match)
            return _trimTrailingUrlPunct(match[0]);
    }
    return "";
}

function _eventTimestamp(value) {
    if (value === null || value === undefined || value === "")
        return NaN;
    if (typeof value === "number")
        return isFinite(value) ? value : NaN;
    if (value && typeof value.getTime === "function")
        return value.getTime();
    var parsed = Date.parse(String(value));
    return isFinite(parsed) ? parsed : NaN;
}

function _formatAgendaItem(ev, startMs, endMs, inProgress, isTomorrow) {
    return {
        title: String(ev.title || ""),
        startMs: startMs,
        endMs: endMs,
        allDay: !!ev.allDay,
        inProgress: !!inProgress,
        isTomorrow: !!isTomorrow,
        joinUrl: extractMeetingUrl(ev)
    };
}

function pickNextAgendaEvent(eventsToday, eventsTomorrow, nowMs) {
    var now = isFinite(Number(nowMs)) ? Number(nowMs) : Date.now();
    var today = Array.isArray(eventsToday) ? eventsToday : [];
    var tomorrow = Array.isArray(eventsTomorrow) ? eventsTomorrow : [];
    var inProgress = [];
    var upcomingToday = [];
    var allDayToday = [];
    for (var i = 0; i < today.length; i++) {
        var ev = today[i];
        if (!ev || ev.completed === true)
            continue;
        var startMs = _eventTimestamp(ev.start);
        if (!isFinite(startMs))
            continue;
        var endMs = _eventTimestamp(ev.end);
        if (!isFinite(endMs) || endMs <= startMs)
            endMs = ev.allDay ? startMs + 86400000 : startMs + 3600000;
        if (ev.allDay) {
            allDayToday.push({ ev: ev, startMs: startMs, endMs: endMs });
            continue;
        }
        if (startMs <= now && endMs > now)
            inProgress.push({ ev: ev, startMs: startMs, endMs: endMs });
        else if (startMs > now)
            upcomingToday.push({ ev: ev, startMs: startMs, endMs: endMs });
    }
    inProgress.sort(function (a, b) { return a.startMs - b.startMs; });
    if (inProgress.length > 0)
        return _formatAgendaItem(inProgress[0].ev, inProgress[0].startMs, inProgress[0].endMs, true, false);
    upcomingToday.sort(function (a, b) { return a.startMs - b.startMs; });
    if (upcomingToday.length > 0)
        return _formatAgendaItem(upcomingToday[0].ev, upcomingToday[0].startMs, upcomingToday[0].endMs, false, false);
    if (allDayToday.length > 0)
        return _formatAgendaItem(allDayToday[0].ev, allDayToday[0].startMs, allDayToday[0].endMs, false, false);
    var timedTomorrow = [];
    for (var j = 0; j < tomorrow.length; j++) {
        var tev = tomorrow[j];
        if (!tev || tev.completed === true || tev.allDay)
            continue;
        var tStart = _eventTimestamp(tev.start);
        if (!isFinite(tStart))
            continue;
        var tEnd = _eventTimestamp(tev.end);
        if (!isFinite(tEnd) || tEnd <= tStart)
            tEnd = tStart + 3600000;
        timedTomorrow.push({ ev: tev, startMs: tStart, endMs: tEnd });
    }
    timedTomorrow.sort(function (a, b) { return a.startMs - b.startMs; });
    if (timedTomorrow.length > 0)
        return _formatAgendaItem(timedTomorrow[0].ev, timedTomorrow[0].startMs, timedTomorrow[0].endMs, false, true);
    return null;
}

function _shelfBasename(fileUri) {
    var clean = String(fileUri || "").replace(/^file:\/\//i, "").replace(/\/+$/, "");
    var slash = clean.lastIndexOf("/");
    var raw = slash >= 0 ? clean.slice(slash + 1) : clean;
    try {
        raw = decodeURIComponent(raw);
    } catch (_e) {
    }
    return raw || clean || "file";
}

function normalizeShelfDrop(dropInput, existingItems, startSeq) {
    var input = dropInput || {};
    var existing = Array.isArray(existingItems) ? existingItems : [];
    var seq = Math.max(1, Number(startSeq) || 1);
    var urls = Array.isArray(input.urls) ? input.urls : [];
    var imageRe = /\.(png|jpe?g|webp|gif|bmp|svg|avif|heic|tiff?)$/i;
    var existingByUri = {};
    for (var e = 0; e < existing.length; e++) {
        var ex = existing[e];
        if (ex && ex.uri)
            existingByUri[ex.uri] = ex;
    }
    var added = [];
    var seenUris = {};
    for (var i = 0; i < urls.length; i++) {
        var rawUrl = String(urls[i] || "").trim().replace(/\r?\n/g, "");
        if (!/^file:\/\//i.test(rawUrl) || seenUris[rawUrl])
            continue;
        seenUris[rawUrl] = true;
        if (existingByUri[rawUrl]) {
            added.push(existingByUri[rawUrl]);
            continue;
        }
        var label = _shelfBasename(rawUrl);
        added.push({
            id: "s" + (seq++),
            kind: imageRe.test(label) ? "image" : "file",
            label: label,
            uri: rawUrl,
            text: ""
        });
    }
    if (added.length === 0) {
        var rawText = String(input.text || "");
        if (rawText.trim().length > 0) {
            added.push({
                id: "s" + (seq++),
                kind: "text",
                label: rawText.replace(/\s+/g, " ").trim().slice(0, 80),
                uri: "",
                text: rawText.slice(0, 65536)
            });
        }
    }
    if (added.length === 0)
        return { items: existing.slice(0, SHELF_MAX_ITEMS), addedCount: 0, nextSeq: seq };
    var next = added.slice();
    for (var k = 0; k < existing.length; k++) {
        var cur = existing[k];
        if (!cur || (cur.uri && seenUris[cur.uri]))
            continue;
        next.push(cur);
    }
    return {
        items: next.slice(0, SHELF_MAX_ITEMS),
        addedCount: added.length,
        nextSeq: seq
    };
}

var POCKET_MAX_HEIGHT = 420;

function pocketSpecFor(pocketKind, availableWidth, availableHeight, liveSource) {
    var maxW = Math.max(240, Number(availableWidth) || 432);
    var maxH = Math.max(120, Math.min(POCKET_MAX_HEIGHT, Number(availableHeight) || POCKET_MAX_HEIGHT));
    var base;
    switch (pocketKind) {
    case "home":
        base = { width: 424, height: 252 };
        break;
    case "media":
        base = { width: 428, height: 242 };
        break;
    case "audioOutput":
        base = { width: 408, height: 272 };
        break;
    case "audioInput":
        base = { width: 408, height: 260 };
        break;
    case "brightness":
        base = { width: 404, height: 212 };
        break;
    case "battery":
        base = { width: 408, height: 228 };
        break;
    case "connectivity":
        base = { width: 416, height: 296 };
        break;
    case "dnd":
        base = { width: 416, height: 296 };
        break;
    case "idleInhibitor":
        base = { width: 416, height: 320 };
        break;
    case "weather":
        base = { width: 424, height: 292 };
        break;
    case "notification":
        base = { width: 428, height: 216 };
        break;
    case "notifications":
        base = { width: 420, height: 312 };
        break;
    case "live":
        base = liveSource === "screenshot" ? { width: 432, height: 296 } : { width: 396, height: 216 };
        break;
    default:
        base = { width: 404, height: 216 };
        break;
    }
    return {
        width: Math.min(maxW, base.width),
        height: Math.min(maxH, base.height)
    };
}

function isNiriInternalWindowCapturePath(path) {
    return /\/dms-window-\d+\.png$/.test(String(path || ""));
}

function _normalizeScreenshotFormat(rawFormat, fileName) {
    var fmt = String(rawFormat || "").trim().toLowerCase();
    if (fmt === "jpg" || fmt === "jpeg")
        return "jpg";
    if (fmt === "ppm")
        return "ppm";
    if (fmt === "png")
        return "png";
    var extMatch = String(fileName || "").toLowerCase().match(/\.(png|jpe?g|ppm)$/);
    if (extMatch)
        return extMatch[1] === "jpeg" ? "jpg" : extMatch[1];
    return "png";
}

function screenshotPayload(capture, labels) {
    var c = capture || {};
    var l = labels || {};
    var filePath = String(c.filePath || "").trim();
    var previewPath = String(c.previewPath || "").trim();
    var hasFile = filePath.length > 0;
    var displayPath = hasFile ? filePath : previewPath;
    var fileUri = hasFile ? fileUrlForPath(filePath) : "";
    var previewUri = displayPath ? fileUrlForPath(displayPath) : "";
    var fileName = hasFile ? (fileUri ? _shelfBasename(fileUri) : filePath.slice(filePath.lastIndexOf("/") + 1)) : "";
    var format = _normalizeScreenshotFormat(c.format, fileName);
    var clipboard = c.clipboard === true;
    var meta = {
        filePath: filePath,
        previewPath: previewPath,
        hasFile: hasFile,
        fileUri: fileUri,
        previewUri: previewUri,
        fileName: fileName,
        format: format,
        clipboard: clipboard,
        width: Number(c.width) || 0,
        height: Number(c.height) || 0
    };
    var payload = {
        category: "media",
        position: "right",
        persistent: false,
        dismissible: true,
        announce: true,
        priorityClass: "high",
        priority: 72,
        preemption: "higher",
        compact: "label",
        stableCompact: "icon",
        icon: "crop_free",
        image: previewUri,
        clickActivity: "live",
        title: hasFile ? (fileName || String(l.capturedTitle || "Screenshot")) : (clipboard ? String(l.clipboardOnlyTitle || "Screenshot copied") : String(l.capturedTitle || "Screenshot")),
        subtitle: hasFile ? (clipboard ? String(l.copiedText || "Copied to clipboard") : String(l.savedText || "Saved")) : (clipboard ? String(l.copiedText || "Copied to clipboard") : ""),
        actions: hasFile ? [
            { id: "annotate", label: String(l.annotateText || "Annotate"), role: "primary" },
            { id: "shelf", label: String(l.shelfText || "Hold on Shelf") },
            { id: "open", label: String(l.openText || "Open") }
        ] : []
    };
    return { meta: meta, payload: payload };
}

function diveTargetForPocket(pocketKind, sectionOverride) {
    switch (pocketKind) {
    case "home":
        return { activity: "home", section: "" };
    case "media":
        return { activity: "media", section: "" };
    case "weather":
        return { activity: "weather", section: "" };
    case "notification":
    case "notifications":
        return { activity: "notificationcenter", section: "" };
    case "audioOutput":
        return { activity: "controlcenter", section: sectionOverride || "audioOutput" };
    case "audioInput":
        return { activity: "controlcenter", section: sectionOverride || "audioInput" };
    case "brightness":
        return { activity: "controlcenter", section: sectionOverride || "brightnessSlider_default" };
    case "battery":
        return { activity: "controlcenter", section: sectionOverride || "battery" };
    case "connectivity":
        return { activity: "controlcenter", section: sectionOverride || "network" };
    case "dnd":
        return { activity: "controlcenter", section: "doNotDisturb" };
    case "idleInhibitor":
        return { activity: "controlcenter", section: "idleInhibitor" };
    default:
        return { activity: "", section: "" };
    }
}
