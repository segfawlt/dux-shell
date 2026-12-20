import assert from "node:assert/strict";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const px = (v, dpr = 1) => Math.round(v * dpr);

test("configuredDockReservationDp reserves enabled docks including autohide, border rings, and notch modes", () => {
    const Clearance = loadScript(new URL("../Common/NotificationDockClearance.js", import.meta.url));
    const DockConfig = loadScript(new URL("../Common/settings/DockConfig.js", import.meta.url));

    const [floatingAutoHide, borderedDock, notchDock, taskbarDock, disabledDock] = DockConfig.normalize([
        { id: "d1", enabled: true, autoHide: true, smartAutoHide: true, mode: "compact", iconSize: 48, spacing: 4, margin: 6, bottomGap: 2 },
        { id: "d2", enabled: true, autoHide: true, mode: "compact", borderEnabled: true, borderThickness: 2, iconSize: 48, spacing: 4, margin: 6, bottomGap: 0 },
        { id: "d3", enabled: true, autoHide: true, mode: "compact", notch: true, borderEnabled: true, borderThickness: 3, iconSize: 48, spacing: 4, margin: 10, bottomGap: 0 },
        { id: "d4", enabled: true, autoHide: false, mode: "taskbar", iconSize: 40, spacing: 4, margin: 12, bottomGap: 8 },
        { id: "d5", enabled: false, autoHide: false, mode: "compact", iconSize: 48, spacing: 4, margin: 6, bottomGap: 0 }
    ]);

    assert.equal(Clearance.configuredDockReservationDp(disabledDock, false, false), 0);
    assert.equal(Clearance.configuredDockReservationDp(null, false, false), 0);
    assert.equal(Clearance.configuredDockReservationDp(floatingAutoHide, false, false), 64);
    assert.equal(Clearance.configuredDockReservationDp(floatingAutoHide, false, true), 56);
    assert.equal(Clearance.configuredDockReservationDp(borderedDock, false, false), 66);
    assert.equal(Clearance.configuredDockReservationDp(notchDock, true, false), 56);
    assert.equal(Clearance.configuredDockReservationDp(taskbarDock, false, false), 48);
});

test("dockEdgeMarginPx distinguishes floating, frame-thickness floating, and connected-frame insets at HiDPI scale", () => {
    const Clearance = loadScript(new URL("../Common/NotificationDockClearance.js", import.meta.url));
    const dock = { enabled: true, autoHide: true, mode: "compact", useOverlayLayer: false, iconSize: 48, spacing: 4, margin: 4, bottomGap: 0 };

    assert.equal(Clearance.dockEdgeMarginPx({
        config: dock,
        usesNotch: false,
        px: v => px(v, 1.5),
        popupDistance: 12,
        frameVisible: false,
        connectedFrameMode: false,
        connectedFrameInsetPx: 0,
        floatingFrameInsetPx: 0,
        connectedCornerPx: 24
    }), 102);

    assert.equal(Clearance.dockEdgeMarginPx({
        config: dock,
        usesNotch: false,
        px: v => px(v, 1.5),
        popupDistance: 12,
        frameVisible: true,
        connectedFrameMode: false,
        connectedFrameInsetPx: 42,
        floatingFrameInsetPx: 18,
        connectedCornerPx: 24
    }), 120);

    assert.equal(Clearance.dockEdgeMarginPx({
        config: dock,
        usesNotch: false,
        px: v => px(v, 1.5),
        popupDistance: 12,
        frameVisible: true,
        connectedFrameMode: true,
        connectedFrameInsetPx: 30,
        floatingFrameInsetPx: 18,
        connectedCornerPx: 24
    }), 150);

    assert.equal(Clearance.dockEdgeMarginPx({
        config: Object.assign({}, dock, { useOverlayLayer: true }),
        usesNotch: false,
        px: v => px(v, 1.5),
        popupDistance: 12,
        frameVisible: true,
        connectedFrameMode: true,
        connectedFrameInsetPx: 30,
        floatingFrameInsetPx: 18,
        connectedCornerPx: 24
    }), 144);
});

test("property invariant: dockEdgeMarginPx exceeds active frame inset + popup gap and grows monotonically", () => {
    const Clearance = loadScript(new URL("../Common/NotificationDockClearance.js", import.meta.url));
    let seed = 0x4728beef;
    const nextRand = () => {
        seed ^= seed << 13;
        seed ^= seed >>> 17;
        seed ^= seed << 5;
        return (seed >>> 0) / 0x100000000;
    };

    for (let i = 0; i < 300; i++) {
        const icon1 = 24 + Math.floor(nextRand() * 40);
        const icon2 = icon1 + Math.floor(nextRand() * 24);
        const spacing = Math.floor(nextRand() * 12);
        const margin = Math.floor(nextRand() * 16);
        const edgeShift = Math.floor(nextRand() * 20) - 4;
        const dpr = 1 + Math.floor(nextRand() * 4) * 0.25;
        const frameVisible = nextRand() > 0.4;
        const connectedFrameMode = frameVisible && nextRand() > 0.5;
        const useOverlayLayer = nextRand() > 0.7;
        const mode = nextRand() > 0.75 ? "taskbar" : "compact";
        const usesNotch = !frameVisible && mode !== "taskbar" && nextRand() > 0.7;
        const floatingFrameInsetPx = frameVisible ? 8 + Math.floor(nextRand() * 16) : 0;
        const connectedFrameInsetPx = frameVisible ? floatingFrameInsetPx + Math.floor(nextRand() * 16) : 0;
        const popupDistance = 8 + Math.floor(nextRand() * 12);
        const connectedCornerPx = 12 + Math.floor(nextRand() * 12);

        const baseParams = {
            usesNotch,
            px: v => Math.round(v * dpr),
            popupDistance,
            frameVisible,
            connectedFrameMode,
            connectedFrameInsetPx,
            floatingFrameInsetPx,
            connectedCornerPx
        };
        const m1 = Clearance.dockEdgeMarginPx(Object.assign({}, baseParams, {
            config: { enabled: true, autoHide: nextRand() > 0.5, mode, useOverlayLayer, iconSize: icon1, spacing, margin, bottomGap: edgeShift }
        }));
        const m2 = Clearance.dockEdgeMarginPx(Object.assign({}, baseParams, {
            config: { enabled: true, autoHide: nextRand() > 0.5, mode, useOverlayLayer, iconSize: icon2, spacing, margin, bottomGap: edgeShift }
        }));

        const activeFrameInset = (connectedFrameMode && !useOverlayLayer) ? connectedFrameInsetPx : (frameVisible ? floatingFrameInsetPx : 0);
        assert.ok(m2 >= m1);
        assert.ok(m1 > activeFrameInset + popupDistance + (connectedFrameMode ? connectedCornerPx : 0));
    }
});
