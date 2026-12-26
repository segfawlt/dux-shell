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
    assert.equal(recStart.title, "REC 01:15");

    const recTick = plain(g.recordingPayload(3661, false, "REC", "Stop"));
    assert.equal(recTick.announce, false);
    assert.equal(recTick.subtitle, "1:01:01");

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
    assert.equal(g.shouldUseInlineVolumeWing("replace", baseState), false);
    assert.equal(g.shouldUseInlineVolumeWing("bar", { ...baseState, mediaPlaying: false }), false);
    assert.equal(g.shouldUseInlineVolumeWing("bar", { ...baseState, activeActivity: "volume" }), false);
    assert.equal(g.shouldUseInlineVolumeWing("bar", { ...baseState, activeActivity: "mediavolume" }), false);
    assert.equal(g.shouldUseInlineVolumeWing("bar", { ...baseState, expanded: true }), false);
    assert.equal(g.shouldUseInlineVolumeWing("bar", { ...baseState, dotMode: true }), false);
    assert.equal(g.shouldUseInlineVolumeWing("bar", { ...baseState, activitiesEnabled: false }), false);
    assert.equal(g.shouldUseInlineVolumeWing("bar", { ...baseState, slotLimit: 0 }), false);
    assert.equal(g.shouldUseInlineVolumeWing("bar", { ...baseState, slotLimit: 1 }), true);
    assert.equal(g.shouldUseInlineVolumeWing("bar", { ...baseState, activeActivity: "media", mediaAvailable: false }), false);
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
