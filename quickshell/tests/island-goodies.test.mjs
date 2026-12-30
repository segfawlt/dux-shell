import assert from "node:assert/strict";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const g = loadScript(new URL("../Common/IslandGoodies.js", import.meta.url));
const plain = v => JSON.parse(JSON.stringify(v));

test("bluetooth cold-start suppression, 0..1 battery scaling, low-battery pulse re-arm, and privacy precedence", () => {
    const mouse = { address: "aa:bb:cc:dd:ee:01", name: "MX Master", connected: true, isAudio: false, batteryAvailable: true, battery: 0.5 };
    const budsNoBat = { address: "aa:bb:cc:dd:ee:02", alias: "Buds", connected: true, isAudio: true, batteryAvailable: false, battery: 0 };
    const cold = g.diffBluetoothAudioDevices(null, [mouse, budsNoBat]);
    assert.equal(cold.event, null);
    assert.deepEqual(Object.keys(plain(cold.nextMap)), ["AA:BB:CC:DD:EE:02"]);

    const budsWithBat = { ...budsNoBat, batteryAvailable: true, battery: 0.88 };
    const batUpdate = g.diffBluetoothAudioDevices(cold.nextMap, [budsWithBat]);
    assert.deepEqual(plain(batUpdate.event), { connected: true, address: "AA:BB:CC:DD:EE:02", name: "Buds", batteryPct: 88 });
    assert.equal(g.formatBluetoothDisplay("Connected", "Disconnected", true, batUpdate.event.batteryPct), "Connected · 88%");
    assert.equal(g.formatBluetoothDisplay("Connected", "Disconnected", false, 88), "Disconnected");

    const removed = g.diffBluetoothAudioDevices(batUpdate.nextMap, []);
    assert.deepEqual(plain(removed.event), { connected: false, address: "AA:BB:CC:DD:EE:02", name: "Buds", batteryPct: -1 });

    const charging = g.shouldPulseLowBattery(false, true, true, true);
    assert.deepEqual(plain(charging), { active: false, pulse: false });
    const unpluggedLow = g.shouldPulseLowBattery(charging.active, true, true, false);
    assert.deepEqual(plain(unpluggedLow), { active: true, pulse: true });
    const steadyLow = g.shouldPulseLowBattery(unpluggedLow.active, true, true, false);
    assert.deepEqual(plain(steadyLow), { active: true, pulse: false });

    const privCold = g.diffPrivacyActivation(null, { mic: true, camera: true });
    assert.equal(privCold.activated, "");
    const privBoth = g.diffPrivacyActivation({ mic: false, camera: false }, { mic: true, camera: true });
    assert.equal(privBoth.activated, "camera");
    const privMic = g.diffPrivacyActivation({ mic: false, camera: true }, { mic: true, camera: true });
    assert.equal(privMic.activated, "mic");
});

test("UDisks2 removable mount extraction, LUKS backing resolution, UTF-8 decoding, and hotplug diffing", () => {
    const nulPath = [...Buffer.from("/run/media/user/USB_💾", "utf8"), 0];
    assert.deepEqual(plain(g.decodeMountPoints({ value: [nulPath, "/mnt/data\0\0"] })), ["/run/media/user/USB_💾", "/mnt/data"]);

    const objects = {
        "/org/freedesktop/UDisks2/drives/NVME0": {
            "org.freedesktop.UDisks2.Drive": { Removable: false, Ejectable: false, MediaRemovable: false, ConnectionBus: "", Model: "Internal NVMe" }
        },
        "/org/freedesktop/UDisks2/block_devices/nvme0n1p2": {
            "org.freedesktop.UDisks2.Block": { Drive: "/org/freedesktop/UDisks2/drives/NVME0", HintSystem: true, HintIgnore: false },
            "org.freedesktop.UDisks2.Filesystem": { MountPoints: ["/"] }
        },
        "/org/freedesktop/UDisks2/block_devices/nvme0n1p1": {
            "org.freedesktop.UDisks2.Block": { Drive: "/org/freedesktop/UDisks2/drives/NVME0", HintSystem: false, HintIgnore: false },
            "org.freedesktop.UDisks2.Filesystem": { MountPoints: ["/boot/efi"] }
        },
        "/org/freedesktop/UDisks2/drives/USB1": {
            "org.freedesktop.UDisks2.Drive": { Removable: false, Ejectable: false, MediaRemovable: false, ConnectionBus: { value: "usb" }, Model: "SanDisk Extreme", Size: 64000 }
        },
        "/org/freedesktop/UDisks2/block_devices/sdb1": {
            "org.freedesktop.UDisks2.Block": { Drive: "/org/freedesktop/UDisks2/drives/USB1", HintSystem: true, HintIgnore: false },
            "org.freedesktop.UDisks2.Filesystem": { MountPoints: ["/run/media/u/sys-usb"] }
        },
        "/org/freedesktop/UDisks2/block_devices/sda1": {
            "org.freedesktop.UDisks2.Block": { Drive: "/org/freedesktop/UDisks2/drives/USB1", HintIgnore: false, HintSystem: false }
        },
        "/org/freedesktop/UDisks2/block_devices/dm_luks": {
            "org.freedesktop.UDisks2.Block": {
                Drive: "/",
                CryptoBackingDevice: "/org/freedesktop/UDisks2/block_devices/sda1",
                IdLabel: { value: "" },
                Size: 32000
            },
            "org.freedesktop.UDisks2.Filesystem": {
                MountPoints: { value: [[...Buffer.from("/run/media/u/vault", "utf8"), 0], "/run/media/u/vault-extra"] }
            }
        }
    };

    const driveId = g.driveActivityId("/org/freedesktop/UDisks2/block_devices/sdb1");
    assert.match(driveId, /^[a-zA-Z0-9_.:-]{1,64}$/);
    const longPrefix = "/org/freedesktop/UDisks2/block_devices/" + "usb_san_disk_ultra_partition_".repeat(3);
    const longA = g.driveActivityId(longPrefix + "part1");
    const longB = g.driveActivityId(longPrefix + "part2");
    assert.match(longA, /^[a-zA-Z0-9_.:-]{1,64}$/);
    assert.notEqual(longA, longB);
    const encodedUrl = g.fileUrlForPath("/run/media/user/My #1?Drive 100%");
    assert.equal(encodedUrl, "file:///run/media/user/My%20%231%3FDrive%20100%25");
    assert.equal(decodeURIComponent(new URL(encodedUrl).pathname), "/run/media/user/My #1?Drive 100%");

    const mounts = plain(g.extractRemovableMounts({ value: objects }));
    assert.deepEqual(Object.keys(mounts), ["/org/freedesktop/UDisks2/block_devices/dm_luks"]);
    const dmEntry = mounts["/org/freedesktop/UDisks2/block_devices/dm_luks"];
    assert.match(dmEntry.activityId, /^[a-zA-Z0-9_.:-]{1,64}$/);
    assert.deepEqual(dmEntry, {
        path: "/org/freedesktop/UDisks2/block_devices/dm_luks",
        activityId: "block_devices_dm_luks",
        mountPoint: "/run/media/u/vault",
        label: "SanDisk Extreme",
        size: 32000
    });

    const coldDiff = plain(g.diffRemovableMounts(null, mounts));
    assert.deepEqual(coldDiff.added, []);
    assert.deepEqual(coldDiff.removed, []);

    const hotAdd = plain(g.diffRemovableMounts({}, mounts));
    assert.equal(hotAdd.added.length, 1);
    assert.equal(hotAdd.added[0].label, "SanDisk Extreme");

    const unplug = plain(g.diffRemovableMounts(mounts, {}));
    assert.deepEqual(unplug.removed, ["/org/freedesktop/UDisks2/block_devices/dm_luks"]);
});

test("media wheel passthrough, touchpad accumulation, song reset, and volume/seek clamps", () => {
    const player = { available: true, volumeSupported: true, volume: 0.98, canSeek: true, position: 2, length: 100 };

    const pass = plain(g.mediaWheelAction("nothing", 120, false, 15, 100, 5, player));
    assert.equal(pass.accepted, false);
    assert.equal(g.mediaWheelAction("volume", 120, false, 0, 100, 5, { ...player, volumeSupported: false }).accepted, false);
    assert.equal(g.mediaWheelAction("seek", 120, false, 0, 100, 5, { ...player, canSeek: false }).accepted, false);

    const tp1 = plain(g.mediaWheelAction("volume", 60, true, 0, 100, 5, player));
    assert.deepEqual(tp1, { accepted: true, remainder: 60, action: "none", value: 0 });
    const tp2 = plain(g.mediaWheelAction("volume", 50, true, tp1.remainder, 100, 5, player));
    assert.deepEqual(tp2, { accepted: true, remainder: 10, action: "volume", value: 0.99 });

    const mouseClampHigh = plain(g.mediaWheelAction("volume", 120, false, 0, 100, 5, player));
    assert.deepEqual(mouseClampHigh, { accepted: true, remainder: 0, action: "volume", value: 1 });
    const mouseClampLow = plain(g.mediaWheelAction("volume", -120, false, 0, 100, 5, { ...player, volume: 0.02 }));
    assert.deepEqual(mouseClampLow, { accepted: true, remainder: 0, action: "volume", value: 0 });

    const prevSong = plain(g.mediaWheelAction("song", 130, false, 0, 100, 5, player));
    assert.deepEqual(prevSong, { accepted: true, remainder: 0, action: "previous", value: 0 });
    const nextSong = plain(g.mediaWheelAction("song", -120, false, 0, 100, 5, player));
    assert.deepEqual(nextSong, { accepted: true, remainder: 0, action: "next", value: 0 });

    const seekLow = plain(g.mediaWheelAction("seek", -120, false, 0, 100, 5, player));
    assert.deepEqual(seekLow, { accepted: true, remainder: 0, action: "seek", value: 0.1 });
    const seekHigh = plain(g.mediaWheelAction("seek", 120, false, 0, 100, 5, { ...player, position: 98 }));
    assert.deepEqual(seekHigh, { accepted: true, remainder: 0, action: "seek", value: 99 });
});

test("recording and timer payloads format durations, progress, and persistence transitions", () => {
    const recStart = plain(g.recordingPayload(75, true, "REC", "Stop"));
    assert.equal(recStart.position, "right");
    assert.equal(recStart.persistent, true);
    assert.equal(recStart.announce, true);
    assert.equal(recStart.clickActivity, "live");
    assert.equal(recStart.title, "01:15");
    assert.equal(recStart.subtitle, "REC");

    const recTick = plain(g.recordingPayload(3661, false, "REC", "Stop"));
    assert.equal(recTick.announce, false);
    assert.equal(recTick.title, "1:01:01");
    assert.equal(recTick.subtitle, "REC");

    const running = plain(g.timerPayload({ label: "Tea", totalSeconds: 200, remainingSeconds: 50, completed: false }, true, {}));
    assert.equal(running.position, "right");
    assert.equal(running.persistent, true);
    assert.equal(running.announce, true);
    assert.equal(running.progress, 0.25);
    assert.equal(running.title, "00:50");
    assert.equal(running.subtitle, "Tea");

    const done = plain(g.timerPayload({ label: "Tea", totalSeconds: 200, remainingSeconds: 0, completed: true }, false, { completedText: "Done", dismissText: "OK" }));
    assert.equal(done.persistent, false);
    assert.equal(done.announce, true);
    assert.equal(done.progress, 0);
    assert.equal(done.subtitle, "Done");
    assert.equal(done.actions[0].id, "dismiss");
});

test("inline volume wing eligibility and payload normalize cleanly for bar and ring styles", () => {
    const baseState = {
        activitiesEnabled: true,
        dotMode: false,
        expanded: false,
        activeActivity: "home",
        mediaAvailable: true,
        mediaPlaying: true
    };
    assert.equal(g.shouldUseInlineVolumeWing("bar", baseState), true);
    assert.equal(g.shouldUseInlineVolumeWing("ring", baseState), true);
    assert.equal(g.shouldUseInlineVolumeWing("bar", { ...baseState, activeActivity: "media", mediaPlaying: false }), true);
    assert.equal(g.shouldUseInlineVolumeWing("bar", { ...baseState, activeActivity: "mediaplayback", mediaPlaying: true }), true);
    assert.equal(g.shouldUseInlineVolumeWing("bar", { ...baseState, mediaPlaying: false, mediaAvailable: false }), true);
    assert.equal(g.shouldUseInlineVolumeWing("ring", { ...baseState, mediaPlaying: false, mediaAvailable: false }), true);
    assert.equal(g.shouldUseInlineVolumeWing("replace", baseState), false);
    assert.equal(g.shouldUseInlineVolumeWing("popout", baseState), false);
    assert.equal(g.shouldUseInlineVolumeWing("bar", { ...baseState, activeActivity: "volume" }), false);
    assert.equal(g.shouldUseInlineVolumeWing("bar", { ...baseState, activeActivity: "mediavolume" }), false);
    assert.equal(g.shouldUseInlineVolumeWing("bar", { ...baseState, expanded: true }), false);
    assert.equal(g.shouldUseInlineVolumeWing("bar", { ...baseState, dotMode: true }), false);
    assert.equal(g.shouldUseInlineVolumeWing("bar", { ...baseState, activitiesEnabled: false }), false);
    assert.equal(g.shouldUseInlineVolumeWing("bar", { ...baseState, slotLimit: 0 }), false);
    assert.equal(g.shouldUseInlineVolumeWing("bar", { ...baseState, slotLimit: 1 }), true);
    assert.equal(g.shouldUseInlineVolumeWing("bar", { ...baseState, activeActivity: "media", mediaAvailable: false }), true);
    assert.equal(g.shouldUseInlineVolumeWing("bar", { ...baseState, activeActivity: "notification" }), false);

    const activities = loadScript(new URL("../Common/IslandActivities.js", import.meta.url));
    const longVolId = g.driveActivityId("vol-" + "HDMI-A-1_".repeat(10) + "island");
    assert.ok(longVolId.length <= 64);
    assert.equal(activities.validId(longVolId), true);

    const now = 10000;
    const defaults = plain(g.volumeWingPayload("bar", {}));
    assert.equal(defaults.payload.icon, "volume_up");
    assert.equal(defaults.payload.title, "0%");
    assert.equal(defaults.payload.priorityClass, "high");
    assert.equal(defaults.payload.priority, 75);

    const bar = plain(g.volumeWingPayload("bar", { icon: "volume_up", title: "72%", ratio: 1.4, ttl: 200, screen: "eDP-1", barId: "top" }));
    assert.equal(bar.source, "volumepeek-bar");
    assert.equal(bar.payload.position, "right");
    assert.equal(bar.payload.persistent, true);
    assert.equal(bar.payload.announce, false);
    assert.equal(bar.payload.clickAction, "expand");
    assert.equal(bar.payload.progress, 1);
    assert.equal(bar.payload.ttl, 500);
    const barEntry = activities.normalize(bar.source, "vol", bar.payload, now);
    assert.equal(barEntry.announce, false);
    assert.equal(barEntry.persistent, true);
    assert.equal(barEntry.expiresAt, now + 500);

    const timerEntry60 = activities.normalize("timer", "t1", { persistent: true, position: "right", priorityClass: "high", priority: 60, title: "01:00" }, now);
    const volEntry75 = activities.normalize(bar.source, longVolId, bar.payload, now);
    const urgentEntry90 = activities.normalize("alert", "u1", { persistent: true, position: "right", priorityClass: "urgent", priority: 90, title: "Alert" }, now);
    assert.equal(activities.stableEntries([timerEntry60, volEntry75], "eDP-1", "top", [], {}, 1)[0].source, bar.source);
    assert.equal(activities.stableEntries([timerEntry60, volEntry75, urgentEntry90], "eDP-1", "top", [], {}, 1)[0].source, "alert");

    const ring = plain(g.volumeWingPayload("ring", { ratio: -0.2, ttl: 2400 }));
    assert.equal(ring.source, "volumepeek-ring");
    assert.equal(ring.payload.progress, 0);
    assert.equal(ring.payload.ttl, 2400);
    const ringEntry = activities.normalize(ring.source, "vol", ring.payload, now);
    assert.equal(ringEntry.announce, false);
    assert.equal(ringEntry.persistent, true);
    assert.equal(ringEntry.expiresAt, now + 2400);
});

test("canExpandSystemActivity covers level, media playback, state, and non-actionable indicators", () => {
    assert.equal(g.canExpandSystemActivity("volume"), true);
    assert.equal(g.canExpandSystemActivity("mediaplayback"), true);
    assert.equal(g.canExpandSystemActivity("bluetooth"), true);
    assert.equal(g.canExpandSystemActivity("airplanemode"), true);
    assert.equal(g.canExpandSystemActivity("powerprofile"), true);
    assert.equal(g.canExpandSystemActivity("keyboardlayout"), false);
    assert.equal(g.canExpandSystemActivity("breakreminder"), false);
    assert.equal(g.canExpandSystemActivity("capslock"), false);
    assert.equal(g.canExpandSystemActivity("numlock"), false);
    assert.equal(g.canExpandSystemActivity("touchpad"), false);
    assert.equal(g.canExpandSystemActivity("inputmethod"), false);
    assert.equal(g.canExpandSystemActivity(""), false);

    const allSystemActivities = [
        "volume", "brightness", "mic", "mediavolume",
        "capslock", "numlock", "touchpad", "keyboardlayout", "inputmethod",
        "audiooutput", "powerprofile", "idleinhibitor", "dnd", "charging",
        "airplanemode", "breakreminder", "mediaplayback", "bluetooth",
        "lowbattery", "privacy"
    ];
    for (const id of allSystemActivities) {
        if (g.canExpandSystemActivity(id))
            assert.notEqual(g.pocketKindForSystem(id), "", `expandable system activity ${id} must map to a Pocket`);
    }
});

test("canDetachPods allows software notches while keeping inline, dot, embedded, free, and wrapped modes attached", () => {
    assert.equal(g.canDetachPods({ slotStyle: "detached", dotMode: false, embedded: false, freeMode: false, notchWraps: false }), true);
    assert.equal(g.canDetachPods({}), true);
    assert.equal(g.canDetachPods({ slotStyle: "inline" }), false);
    assert.equal(g.canDetachPods({ dotMode: true }), false);
    assert.equal(g.canDetachPods({ popupMode: true }), false);
    assert.equal(g.canDetachPods({ embedded: true }), false);
    assert.equal(g.canDetachPods({ freeMode: true }), false);
    assert.equal(g.canDetachPods({ notchWraps: true }), false);
});

test("layoutDetachedPods flanks main pill cleanly, tucks inside edges, and clamps to screen bounds", () => {
    const out = plain(g.layoutDetachedPods(500, 200, [40, 60], [50, 70], 12, 6, 10, 1000));
    assert.deepEqual(out.leadPositions, [382, 428]);
    assert.deepEqual(out.leadTucked, [500, 500]);
    assert.deepEqual(out.trailPositions, [712, 768]);
    assert.deepEqual(out.trailTucked, [650, 630]);
    assert.equal(out.clusterStart, 382);
    assert.equal(out.clusterEnd, 838);

    const clamped = plain(g.layoutDetachedPods(40, 100, [60], [80], 16, 6, 8, 220));
    assert.deepEqual(clamped.leadPositions, [8]);
    assert.deepEqual(clamped.trailPositions, [140]);
    assert.equal(clamped.clusterStart, 8);
    assert.equal(clamped.clusterEnd, 220);
});

test("compactCrossForActivity elevates transient HUD heights and keeps idle, vertical, and dot faces compact", () => {
    assert.equal(g.compactCrossForActivity("home", 38, false, false), 38);
    assert.equal(g.compactCrossForActivity("media", 38, false, false), 38);
    assert.equal(g.compactCrossForActivity("mediaplayback", 38, false, false), 58);
    assert.equal(g.compactCrossForActivity("volume", 38, false, false), 52);
    assert.equal(g.compactCrossForActivity("volume", 38, false, false, "detailed"), 52);
    assert.equal(g.compactCrossForActivity("volume", 38, false, false, "compact"), 38);
    assert.equal(g.compactCrossForActivity("mediavolume", 38, false, false, "compact"), 38);
    assert.equal(g.compactCrossForActivity("brightness", 38, false, false, "compact"), 52);
    assert.equal(g.compactCrossForActivity("brightness", 38, false, false), 52);
    assert.equal(g.compactCrossForActivity("live", 38, false, false), 52);
    assert.equal(g.compactCrossForActivity("bluetooth", 38, false, false), 48);
    assert.equal(g.compactCrossForActivity("capslock", 38, false, false), 44);
    assert.equal(g.compactCrossForActivity("mediaplayback", 38, true, false), 38);
    assert.equal(g.compactCrossForActivity("volume", 38, false, true), 38);
    assert.equal(g.compactCrossForActivity("live", 28, false, false, undefined, true), 28);
    assert.equal(g.compactCrossForActivity("mediaplayback", 28, false, false, undefined, true), 28);
    assert.equal(g.compactCrossForActivity("volume", 28, false, false, "detailed", true), 28);
    assert.equal(g.compactCrossForActivity("bluetooth", 28, false, false, undefined, true), 28);
    assert.equal(g.compactCrossForActivity("capslock", 28, false, false, undefined, true), 28);
    assert.equal(g.compactCrossForActivity("volume", 28, true, false, "detailed", true), 28);
});

test("usesInlineSystemLevel aligns inline layout across height, compact volume style, vertical, and notch ears", () => {
    assert.equal(g.usesInlineSystemLevel("volume", 54, 44, false, 0, "detailed"), false);
    assert.equal(g.usesInlineSystemLevel("volume", 40, 44, false, 0, "detailed"), true);
    assert.equal(g.usesInlineSystemLevel("volume", 48, 44, false, 0, "compact"), true);
    assert.equal(g.usesInlineSystemLevel("mediavolume", 48, 44, false, 0, "compact"), true);
    assert.equal(g.usesInlineSystemLevel("brightness", 48, 44, false, 0, "compact"), false);
    assert.equal(g.usesInlineSystemLevel("volume", 40, 44, false, 160, "compact"), false);
    assert.equal(g.usesInlineSystemLevel("volume", 40, 44, true, 0, "compact"), false);
});

test("privacyPodPayload distinguishes mic, muted mic, camera, and combined states with mute action", () => {
    const activities = loadScript(new URL("../Common/IslandActivities.js", import.meta.url));
    const labels = { cameraTitle: "Camera", micTitle: "Microphone", bothTitle: "Camera · Mic", mutedTitle: "Muted", activeText: "Active", muteText: "Mute", unmuteText: "Unmute" };

    assert.equal(g.privacyPodPayload(false, false, false, labels), null);

    const mic = plain(g.privacyPodPayload(true, false, false, labels));
    assert.equal(mic.severity, "warning");
    assert.equal(mic.icon, "mic");
    assert.equal(mic.title, "Microphone");
    assert.equal(mic.clickActivity, "live");
    assert.deepEqual(mic.actions, [{ id: "toggle-mute", label: "Mute", role: "primary" }]);
    const micNorm = activities.normalize("privacy", "sensors", mic, 1000);
    assert.equal(micNorm.persistent, true);
    assert.equal(micNorm.announce, false);

    const muted = plain(g.privacyPodPayload(true, true, false, labels));
    assert.equal(muted.icon, "mic_off");
    assert.equal(muted.title, "Muted");
    assert.equal(muted.actions[0].label, "Unmute");

    const zeroVolUnmuted = plain(g.privacyPodPayload(true, true, false, Object.assign({}, labels, { actionMuted: false })));
    assert.equal(zeroVolUnmuted.title, "Muted");
    assert.equal(zeroVolUnmuted.actions[0].label, "Mute");

    const cam = plain(g.privacyPodPayload(false, false, true, labels));
    assert.equal(cam.severity, "error");
    assert.equal(cam.icon, "camera_video");
    assert.equal(cam.title, "Camera");
    assert.deepEqual(cam.actions, []);

    const both = plain(g.privacyPodPayload(true, false, true, labels));
    assert.equal(both.severity, "error");
    assert.equal(both.title, "Camera · Mic");
    assert.equal(both.subtitle, "Active");
    assert.equal(both.actions.length, 1);

    const bothMuted = plain(g.privacyPodPayload(true, true, true, labels));
    assert.equal(bothMuted.severity, "error");
    assert.equal(bothMuted.title, "Camera · Muted");
    assert.equal(bothMuted.subtitle, "Muted");
    assert.equal(bothMuted.actions[0].label, "Unmute");
});

test("notchContourSegments emits numeric arcs and lines matching all four edges without SVG strings", () => {
    const top = plain(g.notchContourSegments("top", 200, 40, 12, 12, 0, 0, 80, 18));
    assert.equal(top.xOffset, -12);
    assert.equal(top.boxWidth, 224);
    assert.equal(top.startX, 0);
    assert.equal(top.startY, 0);
    assert.equal(top.segments.length, 7);
    assert.deepEqual(top.segments[0], { type: "arc", x: 12, y: 12, rx: 12, ry: 12, ccw: false });
    assert.deepEqual(top.segments[2], { type: "arc", x: 32, y: 40, rx: 20, ry: 20, ccw: true });
    assert.deepEqual(top.segments[6], { type: "arc", x: 224, y: 0, rx: 12, ry: 12, ccw: false });

    const bottom = plain(g.notchContourSegments("bottom", 180, 38, 10, 10, 16, 16, 0, 0));
    assert.equal(bottom.startY, 38);
    assert.equal(bottom.segments[0].ccw, true);
    assert.equal(bottom.segments[bottom.segments.length - 1].x, 200);

    const left = plain(g.notchContourSegments("left", 40, 160, 8, 8, 0, 14, 0, 14));
    assert.equal(left.boxHeight, 176);
    assert.equal(left.segments[0].ccw, true);

    const right = plain(g.notchContourSegments("right", 40, 160, 8, 8, 14, 0, 14, 0));
    assert.equal(right.startX, 40);
    assert.equal(right.segments[0].ccw, false);

    const flat = plain(g.notchContourSegments("top", 100, 30, 0, 0, 0, 0, 10, 10));
    assert.equal(flat.xOffset, 0);
    assert.equal(flat.boxWidth, 100);
    assert.equal(flat.startX, 0);
    assert.equal(flat.startY, 0);
    assert.equal(flat.segments.every(s => s.type !== "arc" || (s.rx > 0 && s.ry > 0)), true);

    // Tall flare + rounded bottom must clamp flare height so the corner arc stays tangent.
    const clampedTop = plain(g.notchContourSegments("top", 160, 38, 24, 30, 0, 0, 19, 19));
    assert.deepEqual(clampedTop.segments[0], { type: "arc", x: 24, y: 19, rx: 24, ry: 19, ccw: false });
    assert.deepEqual(clampedTop.segments[1], { type: "line", x: 24, y: 19 });
    assert.deepEqual(clampedTop.segments[2], { type: "arc", x: 43, y: 38, rx: 19, ry: 19, ccw: true });

    assert.equal(g.notchContourSegments("top", 0, 30, 8, 8, 0, 0, 8, 8).segments.length, 0);
});

test("asymmetricCrossfade avoids 50/50 overlap and detachedPodOffset tracks live spring edges", () => {
    const approx = (a, b) => assert.ok(Math.abs(a - b) < 1e-9, `${a} != ${b}`);
    assert.deepEqual(plain(g.asymmetricCrossfade(0)), { outOpacity: 1, inOpacity: 0 });
    const mid = plain(g.asymmetricCrossfade(0.25));
    approx(mid.outOpacity, 1 - 0.25 / 0.35);
    assert.equal(mid.inOpacity, 0);
    const cross = plain(g.asymmetricCrossfade(0.35));
    assert.equal(cross.outOpacity, 0);
    approx(cross.inOpacity, 0.1 / 0.75);
    assert.deepEqual(plain(g.asymmetricCrossfade(1)), { outOpacity: 0, inOpacity: 1 });
    assert.deepEqual(plain(g.asymmetricCrossfade(-0.5)), { outOpacity: 1, inOpacity: 0 });
    assert.deepEqual(plain(g.asymmetricCrossfade(1.5)), { outOpacity: 0, inOpacity: 1 });

    // Lead edge moved left by 12px; trail edge moved right by 20px (100+200 -> 88+232).
    assert.equal(g.detachedPodOffset(false, 88, 232, 100, 200), -12);
    assert.equal(g.detachedPodOffset(true, 88, 232, 100, 200), 20);
    assert.equal(g.detachedPodOffset(false, 100, 200, 100, 200), 0);
    assert.equal(g.detachedPodOffset(true, 100, 200, 100, 200), 0);
});

test("3-tier Pocket routing, clamping, and dive targets cover system, home, and pod entries", () => {
    assert.equal(g.pocketKindForSystem("volume"), "audioOutput");
    assert.equal(g.pocketKindForSystem("mediavolume"), "audioOutput");
    assert.equal(g.pocketKindForSystem("audiooutput"), "audioOutput");
    assert.equal(g.pocketKindForSystem("mic"), "audioInput");
    assert.equal(g.pocketKindForSystem("privacy"), "audioInput");
    assert.equal(g.pocketKindForSystem("brightness"), "brightness");
    assert.equal(g.pocketKindForSystem("charging"), "battery");
    assert.equal(g.pocketKindForSystem("lowbattery"), "battery");
    assert.equal(g.pocketKindForSystem("powerprofile"), "battery");
    assert.equal(g.pocketKindForSystem("bluetooth"), "connectivity");
    assert.equal(g.pocketKindForSystem("airplanemode"), "connectivity");
    assert.equal(g.pocketKindForSystem("dnd"), "dnd");
    assert.equal(g.pocketKindForSystem("idleinhibitor"), "idleInhibitor");
    assert.equal(g.pocketKindForSystem("mediaplayback"), "media");
    assert.equal(g.pocketKindForSystem("capslock"), "");
    assert.equal(g.pocketKindForSystem("breakreminder"), "");

    assert.equal(g.pocketKindForDashActivity("", true), "home");
    assert.equal(g.pocketKindForDashActivity("home", true), "home");
    assert.equal(g.pocketKindForDashActivity("weather", true), "weather");
    assert.equal(g.pocketKindForDashActivity("media", true), "media");
    assert.equal(g.pocketKindForDashActivity("media", false), "home");
    assert.equal(g.pocketKindForDashActivity("notificationcenter", true), "notifications");
    assert.equal(g.pocketKindForDashActivity("wallpaper", true), "");
    assert.equal(g.pocketKindForDashActivity("wellbeing", true), "");
    assert.equal(g.pocketKindForDashActivity("profiles", true), "");

    assert.equal(g.pocketKindForEntry({ source: "volumepeek-bar" }), "audioOutput");
    assert.equal(g.pocketKindForEntry({ source: "volumepeek-ring" }), "audioOutput");
    assert.equal(g.pocketKindForEntry({ source: "privacy" }), "audioInput");
    assert.equal(g.pocketKindForEntry({ source: "vpn" }), "connectivity");
    assert.equal(g.pocketKindForEntry({ source: "timer" }), "live");
    assert.equal(g.pocketKindForEntry({ source: "recording" }), "live");
    assert.equal(g.pocketKindForEntry({ source: "drive" }), "live");
    assert.equal(g.pocketKindForEntry({ source: "custom-plugin" }), "live");
    assert.equal(g.pocketKindForEntry(null), "");

    const clamped = plain(g.pocketSpecFor("weather", 320, 200));
    assert.deepEqual(clamped, { width: 320, height: 200 });
    const normal = plain(g.pocketSpecFor("media", 1200, 800));
    assert.ok(normal.width >= 388 && normal.width <= 432);
    assert.ok(normal.height > 120 && normal.height < 400);
    assert.equal(g.POCKET_MAX_HEIGHT, 420);
    assert.ok(g.pocketSpecFor("notifications", 1200, 1080).height <= g.POCKET_MAX_HEIGHT);
    assert.deepEqual(plain(g.pocketSpecFor("live", 1200, 800, "screenshot")), { width: 432, height: 296 });
    assert.deepEqual(plain(g.pocketSpecFor("live", 1200, 800, "timer")), { width: 396, height: 216 });

    assert.deepEqual(plain(g.diveTargetForPocket("home")), { activity: "home", section: "" });
    assert.deepEqual(plain(g.diveTargetForPocket("media")), { activity: "media", section: "" });
    assert.deepEqual(plain(g.diveTargetForPocket("weather")), { activity: "weather", section: "" });
    assert.deepEqual(plain(g.diveTargetForPocket("notification")), { activity: "notificationcenter", section: "" });
    assert.deepEqual(plain(g.diveTargetForPocket("notifications")), { activity: "notificationcenter", section: "" });
    assert.deepEqual(plain(g.diveTargetForPocket("audioOutput")), { activity: "controlcenter", section: "audioOutput" });
    assert.deepEqual(plain(g.diveTargetForPocket("connectivity", "bluetooth")), { activity: "controlcenter", section: "bluetooth" });
    assert.deepEqual(plain(g.diveTargetForPocket("dnd")), { activity: "controlcenter", section: "doNotDisturb" });
    assert.deepEqual(plain(g.diveTargetForPocket("idleInhibitor")), { activity: "controlcenter", section: "idleInhibitor" });
    assert.deepEqual(plain(g.diveTargetForPocket("live")), { activity: "", section: "" });
});

test("recordingPayload uses Hide default and keeps optional detail in status", () => {
    const rec = plain(g.recordingPayload(12, true, "Record", undefined, "obs"));
    assert.equal(rec.actions[0].id, "stop");
    assert.equal(rec.actions[0].label, "Hide");
    assert.equal(rec.title, "00:12");
    assert.equal(rec.subtitle, "Record");
    assert.equal(rec.status, "obs");
});

test("activeLrcLine parses LRC timestamps, multi-tag lines, and ignores plain text", () => {
    const lrc = [
        "[00:00.00]Intro beat",
        "[00:12.50][00:45.00]Waiting in a car",
        "[00:24.00]Waiting for a ride in the dark",
        "[01:00]City lights glow"
    ].join("\n");
    assert.equal(g.activeLrcLine(lrc, 0), "Intro beat");
    assert.equal(g.activeLrcLine(lrc, 12.4), "Intro beat");
    assert.equal(g.activeLrcLine(lrc, 12.5), "Waiting in a car");
    assert.equal(g.activeLrcLine(lrc, 30), "Waiting for a ride in the dark");
    assert.equal(g.activeLrcLine(lrc, 45.2), "Waiting in a car");
    assert.equal(g.activeLrcLine(lrc, 62), "City lights glow");
    assert.equal(g.activeLrcLine("Plain lyric without timestamps", 10), "");
    assert.equal(g.activeLrcLine("", 10), "");
});

test("parseLrcCues, lyricTripletFromCues, and lyricTripletFromControllerLines resolve triplets and collapse empties", () => {
    const lrc = [
        "[00:05.00]Waiting in a car",
        "[00:12.00]",
        "[00:20.00]The night city grows",
        "[00:30.00]Neon fading"
    ].join("\n");
    const cues = plain(g.parseLrcCues(lrc));
    assert.equal(cues.length, 4);
    assert.equal(g.lyricTripletFromCues([], 10), null);
    assert.equal(g.lyricTripletFromCues([{ t: 0, text: "   " }], 10), null);

    const before = plain(g.lyricTripletFromCues(cues, 2));
    assert.equal(before.prev, null);
    assert.equal(before.current.isBreak, true);
    assert.equal(before.next.text, "Waiting in a car");

    const gap = plain(g.lyricTripletFromCues(cues, 15));
    assert.equal(gap.prev.text, "Waiting in a car");
    assert.equal(gap.current.isBreak, true);
    assert.equal(gap.next.text, "The night city grows");

    const active = plain(g.lyricTripletFromCues(cues, 21));
    assert.equal(active.prev.text, "Waiting in a car");
    assert.equal(active.current.text, "The night city grows");
    assert.equal(active.current.isBreak, false);
    assert.equal(active.next.text, "Neon fading");

    const lines = [
        { t: 1, parts: [{ x: "First", background: false, w: [{ x: "First" }] }, { x: "(oh)", background: true }] },
        { t: 5, parts: [{ x: "   ", background: false }] },
        { t: 9, parts: [{ x: "Second", background: false }] }
    ];
    assert.equal(g.lyricTripletFromControllerLines([{ t: 0, parts: [{ x: "" }] }], 0), null);
    const ctrl = plain(g.lyricTripletFromControllerLines(lines, 2));
    assert.equal(ctrl.prev.text, "First");
    assert.equal(ctrl.prev.hasWords, true);
    assert.equal(ctrl.current.text, "Second");
    assert.equal(ctrl.current.lineIndex, 2);
    assert.equal(ctrl.next, null);
});

test("extractMeetingUrl, pickNextAgendaEvent, and normalizeShelfDrop handle desk nook edge cases", () => {
    assert.equal(g.extractMeetingUrl({ url: "https://example.com/room?id=1)." }), "https://example.com/room?id=1");
    assert.equal(g.extractMeetingUrl({ url: "http://meet.google.com/abc" }), "");
    assert.equal(g.extractMeetingUrl({ description: "Docs: https://example.com/spec Join: https://meet.google.com/abc-defg-hij." }), "https://meet.google.com/abc-defg-hij");
    assert.equal(g.extractMeetingUrl({ location: "https://us02web.zoom.us/j/123456" }), "https://us02web.zoom.us/j/123456");
    assert.equal(g.extractMeetingUrl({ description: "See https://example.com/notes" }), "");

    const now = Date.UTC(2026, 11, 28, 10, 0, 0);
    const today = [
        { title: "Done task", start: now - 3600000, allDay: true, completed: true },
        { title: "All day", start: now - 3600000, allDay: true },
        { title: "Upcoming", start: now + 1800000, end: now + 5400000, location: "https://meet.google.com/aaa-bbbb-ccc" },
        { title: "Standup", start: now - 300000, end: now + 1500000, url: "https://zoom.us/j/999" }
    ];
    const tomorrow = [{ title: "Tomorrow sync", start: now + 86400000, end: now + 90000000 }];
    assert.equal(plain(g.pickNextAgendaEvent(today, tomorrow, now)).title, "Standup");
    assert.equal(plain(g.pickNextAgendaEvent(today, tomorrow, now)).inProgress, true);
    assert.equal(plain(g.pickNextAgendaEvent(today, tomorrow, now)).joinUrl, "https://zoom.us/j/999");
    assert.equal(plain(g.pickNextAgendaEvent(today.slice(0, 3), tomorrow, now)).title, "Upcoming");
    assert.equal(plain(g.pickNextAgendaEvent(today.slice(0, 2), tomorrow, now)).title, "All day");
    assert.equal(plain(g.pickNextAgendaEvent([], tomorrow, now)).isTomorrow, true);
    assert.equal(g.pickNextAgendaEvent([], [{ title: "Tom all day", start: now + 86400000, allDay: true }], now), null);

    const drop1 = plain(g.normalizeShelfDrop({
        urls: ["file:///tmp/my%20photo.PNG", "https://ignored.example/x", "file:///tmp/notes.txt"],
        text: "ignored when urls present"
    }, [], 1));
    assert.equal(drop1.addedCount, 2);
    assert.equal(drop1.items[0].kind, "image");
    assert.equal(drop1.items[0].label, "my photo.PNG");
    assert.equal(drop1.items[1].kind, "file");
    assert.equal(drop1.nextSeq, 3);

    const drop2 = plain(g.normalizeShelfDrop({ urls: ["file:///tmp/notes.txt"] }, drop1.items, drop1.nextSeq));
    assert.equal(drop2.items.length, 2);
    assert.equal(drop2.items[0].label, "notes.txt");
    assert.equal(drop2.items[0].id, drop1.items[1].id);

    const dropText = plain(g.normalizeShelfDrop({ urls: [], text: "hello\n  world   snippet" }, drop2.items, drop2.nextSeq));
    assert.equal(dropText.items[0].kind, "text");
    assert.equal(dropText.items[0].label, "hello world snippet");

    let cur = [];
    let seq = 1;
    for (let i = 0; i < 10; i++) {
        const res = g.normalizeShelfDrop({ text: "item " + i }, cur, seq);
        cur = res.items;
        seq = res.nextSeq;
    }
    assert.equal(cur.length, g.SHELF_MAX_ITEMS);
    assert.equal(cur[0].label, "item 9");
});

test("FluidGeometry expandedOpacity fades out early on collapse while delaying fade-in on expand", () => {
    const fluid = loadScript(new URL("../Common/FluidGeometry.js", import.meta.url));
    assert.equal(fluid.expandedOpacity(0.85, false), 1);
    assert.ok(fluid.expandedOpacity(0.85, true) < 0.8);
    assert.equal(fluid.expandedOpacity(0.50, true), 0);
    assert.equal(fluid.expandedOpacity(0.50), fluid.expandedOpacity(0.50, false));
});

test("setExpiryHeld pauses TTL under hover, refreshes on re-publish, and resumes on release", async () => {
    const { readFileSync } = await import("node:fs");
    const vm = await import("node:vm");
    const activities = loadScript(new URL("../Common/IslandActivities.js", import.meta.url));
    let now = 1000;
    const expiry = { interval: 0, running: false, stop() { this.running = false; }, start() { this.running = true; } };
    const scope = vm.createContext({
        Activities: activities, entries: [], renderers: {}, publicationRevision: 0, sessions: [],
        pendingHosts: {}, announcedHosts: {}, heldExpiries: {}, actionQueue: [],
        Date: { now: () => now }, expiry, actionInvoked() {}, Quickshell: { execDetached() {} }
    });
    scope.root = scope;
    const source = readFileSync(new URL("../Services/IslandActivityService.qml", import.meta.url), "utf8");
    for (const match of source.matchAll(/^    function (\w+)\([^\n]*\) \{\n[\s\S]*?^    \}/gm))
        vm.runInContext(match[0], scope);

    assert.equal(scope.publish("volumepeek-bar", "v1", { title: "50%", persistent: true, ttl: 2200, announce: false }), true);
    assert.equal(scope.entries[0].expiresAt, 3200);
    now = 2500;
    const key = activities.identity({ source: "volumepeek-bar", id: "v1" });
    // Monitor A and Monitor B both hover the same entry.
    assert.equal(scope.setExpiryHeld("volumepeek-bar", "v1", true), true);
    assert.equal(scope.heldExpiries[key].count, 1);
    assert.equal(scope.entries[0].expiresAt, 0);
    assert.equal(expiry.running, false);

    assert.equal(scope.setExpiryHeld("volumepeek-bar", "v1", true), true);
    assert.equal(scope.heldExpiries[key].count, 2);

    // Monitor A releases first: entry must stay paused for Monitor B.
    now = 3500;
    assert.equal(scope.setExpiryHeld("volumepeek-bar", "v1", false), true);
    assert.equal(scope.heldExpiries[key].count, 1);
    assert.equal(scope.entries[0].expiresAt, 0);
    assert.equal(expiry.running, false);

    // Re-publish while hovered keeps expiry paused, preserves count, and stores renewed TTL.
    now = 4000;
    assert.equal(scope.publish("volumepeek-bar", "v1", { title: "60%", persistent: true, ttl: 2200, announce: false }), true);
    assert.equal(scope.entries[0].expiresAt, 0);
    assert.equal(scope.heldExpiries[key].count, 1);

    // Monitor B releases: timer resumes with the refreshed remaining TTL.
    now = 6000;
    assert.equal(scope.setExpiryHeld("volumepeek-bar", "v1", false), true);
    assert.equal(scope.entries[0].expiresAt, 8200);
    assert.equal(expiry.running, true);
    assert.equal(expiry.interval, 2200);
    assert.equal(Object.keys(scope.heldExpiries).length, 0);

    // Extra release is a no-op.
    assert.equal(scope.setExpiryHeld("volumepeek-bar", "v1", false), false);

    // Updating a held entry to persistent without TTL clears remaining and does not resurrect expiry on release.
    assert.equal(scope.setExpiryHeld("volumepeek-bar", "v1", true), true);
    assert.equal(scope.publish("volumepeek-bar", "v1", { title: "Sticky", persistent: true, ttl: 0, announce: false }), true);
    assert.equal(scope.heldExpiries[key].remaining, 0);
    assert.equal(scope.setExpiryHeld("volumepeek-bar", "v1", false), true);
    assert.equal(scope.entries[0].expiresAt, 0);
    assert.equal(expiry.running, false);

    // Failed announce publish while held must not clobber heldExpiries.
    assert.equal(scope.publish("volumepeek-bar", "v1", { title: "Timed", persistent: true, ttl: 2200, announce: false }), true);
    assert.equal(scope.setExpiryHeld("volumepeek-bar", "v1", true), true);
    const beforeFailed = plain(scope.heldExpiries[key]);
    scope.sessions.push({
        hostKey: "h1", accepts: () => true, canEnqueue: () => false, contains: () => false, enqueue() {}, remove() {}
    });
    assert.equal(scope.publish("volumepeek-bar", "v1", { title: "Drop", persistent: false, duration: 5000, announce: true }), false);
    assert.deepEqual(plain(scope.heldExpiries[key]), beforeFailed);
    scope.sessions.pop();

    // Removing a double-held entry clears its hold record.
    assert.equal(scope.setExpiryHeld("volumepeek-bar", "v1", true), true);
    assert.equal(Object.keys(scope.heldExpiries).length, 1);
    assert.equal(scope.remove("volumepeek-bar", "v1"), true);
    assert.equal(Object.keys(scope.heldExpiries).length, 0);
});

test("screenshotPayload handles saved files, clipboard-only captures, encoding, formats, and niri internal paths", () => {
    const activities = loadScript(new URL("../Common/IslandActivities.js", import.meta.url));
    const labels = {
        capturedTitle: "Screenshot",
        clipboardOnlyTitle: "Screenshot copied",
        copiedText: "Copied to clipboard",
        savedText: "Saved",
        annotateText: "Annotate",
        shelfText: "Hold on Shelf",
        openText: "Open"
    };

    const saved = plain(g.screenshotPayload({
        filePath: "/home/u/Pictures/My Shot 100% 日本語.JPEG",
        clipboard: false,
        format: "jpeg",
        width: 1920,
        height: 1080
    }, labels));
    assert.equal(saved.meta.hasFile, true);
    assert.equal(saved.meta.fileName, "My Shot 100% 日本語.JPEG");
    assert.equal(saved.meta.format, "jpg");
    assert.equal(saved.meta.fileUri, "file:///home/u/Pictures/My%20Shot%20100%25%20%E6%97%A5%E6%9C%AC%E8%AA%9E.JPEG");
    assert.equal(saved.meta.previewUri, saved.meta.fileUri);
    assert.equal(saved.payload.image, saved.meta.fileUri);
    assert.equal(saved.payload.image.includes("?"), false);
    assert.equal(saved.payload.subtitle, "Saved");
    assert.equal(saved.payload.persistent, false);
    assert.equal(saved.payload.announce, true);
    assert.equal(saved.payload.priorityClass, "high");
    assert.equal(saved.payload.priority, 72);
    assert.equal(saved.payload.preemption, "higher");
    assert.deepEqual(saved.payload.actions.map(a => a.id), ["annotate", "shelf", "open"]);
    const normSaved = activities.normalize("screenshot", "ss1", saved.payload, 1000);
    assert.equal(normSaved.image, saved.meta.fileUri);
    assert.equal(normSaved.actions.length, 3);

    const inferredExt = plain(g.screenshotPayload({ filePath: "/tmp/shot.ppm", clipboard: true }, labels));
    assert.equal(inferredExt.meta.format, "ppm");
    assert.equal(inferredExt.payload.subtitle, "Copied to clipboard");

    const clipOnly = plain(g.screenshotPayload({
        filePath: "",
        previewPath: "/run/user/1000/dms-ss-clip-10-20.png",
        clipboard: true,
        format: ""
    }, labels));
    assert.equal(clipOnly.meta.hasFile, false);
    assert.equal(clipOnly.meta.fileUri, "");
    assert.equal(clipOnly.meta.previewUri, "file:///run/user/1000/dms-ss-clip-10-20.png");
    assert.equal(clipOnly.meta.format, "png");
    assert.equal(clipOnly.payload.title, "Screenshot copied");
    assert.equal(clipOnly.payload.subtitle, "Copied to clipboard");
    assert.deepEqual(clipOnly.payload.actions, []);

    const neitherFileNorClip = plain(g.screenshotPayload({
        filePath: "",
        previewPath: "/run/user/1000/dms-ss-clip-10-21.png",
        clipboard: false
    }, labels));
    assert.equal(neitherFileNorClip.payload.title, "Screenshot");
    assert.equal(neitherFileNorClip.payload.subtitle, "");
    assert.deepEqual(neitherFileNorClip.payload.actions, []);

    assert.equal(g.isNiriInternalWindowCapturePath("/run/user/1000/dms-window-12345.png"), true);
    assert.equal(g.isNiriInternalWindowCapturePath("file:///tmp/dms-window-99.png"), true);
    assert.equal(g.isNiriInternalWindowCapturePath("/home/u/Pictures/Screenshot.png"), false);
    assert.equal(g.isNiriInternalWindowCapturePath(""), false);
});
