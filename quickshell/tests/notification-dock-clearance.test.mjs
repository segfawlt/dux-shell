import { readFileSync } from "node:fs";
import vm from "node:vm";
import assert from "node:assert/strict";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const px = (v, dpr = 1) => Math.round(v * dpr);

test("configuredDockReservationDp returns 0 for disabled, null, or malformed thickness inputs", () => {
    const Clearance = loadScript(new URL("../Common/NotificationDockClearance.js", import.meta.url));

    assert.equal(Clearance.configuredDockReservationDp(null, false, false), 0);
    assert.equal(Clearance.configuredDockReservationDp(undefined, false, false), 0);
    assert.equal(Clearance.configuredDockReservationDp({ enabled: false, iconSize: 48, spacing: 4 }, false, false), 0);
    assert.equal(Clearance.configuredDockReservationDp({ enabled: true, iconSize: 0, spacing: 0 }, false, false), 0);
    assert.equal(Clearance.configuredDockReservationDp({ enabled: true, iconSize: -10, spacing: 0 }, false, false), 0);
    assert.equal(Clearance.configuredDockReservationDp({ enabled: true, iconSize: Number.NaN, spacing: 4 }, false, false), 0);
    assert.equal(Clearance.configuredDockReservationDp({ enabled: true, iconSize: 48, spacing: Number.NaN }, false, false), 0);
    assert.equal(Clearance.configuredDockReservationDp({ enabled: true, iconSize: 48, spacing: true }, false, false), 0);
    assert.equal(Clearance.configuredDockReservationDp({ enabled: true, iconSize: Number.POSITIVE_INFINITY, spacing: 4 }, false, false), 0);
    assert.equal(Clearance.configuredDockReservationDp({ enabled: true, iconSize: 48, spacing: null }, false, false), 48);
    assert.equal(Clearance.configuredDockReservationDp({ enabled: true, iconSize: 48, spacing: -20 }, false, false), 48);
});

test("configuredDockReservationDp handles borderThickness=0, bordered floating, notch, taskbar, and connected-frame docks", () => {
    const Clearance = loadScript(new URL("../Common/NotificationDockClearance.js", import.meta.url));
    const DockConfig = loadScript(new URL("../Common/settings/DockConfig.js", import.meta.url));

    const [floating, bordered2, bordered0, borderedNeg, notch, taskbar] = DockConfig.normalize([
        { id: "f1", enabled: true, autoHide: true, smartAutoHide: true, mode: "compact", iconSize: 48, spacing: 4, margin: 6, bottomGap: 2 },
        { id: "b2", enabled: true, autoHide: true, mode: "compact", borderEnabled: true, borderThickness: 2, iconSize: 48, spacing: 4, margin: 6, bottomGap: 0 },
        { id: "b0", enabled: true, autoHide: true, mode: "compact", borderEnabled: true, borderThickness: 0, iconSize: 48, spacing: 4, margin: 6, bottomGap: 0 },
        { id: "bn", enabled: true, autoHide: true, mode: "compact", borderEnabled: true, borderThickness: -5, iconSize: 48, spacing: 4, margin: 6, bottomGap: 0 },
        { id: "n1", enabled: true, autoHide: true, mode: "compact", notch: true, borderEnabled: true, borderThickness: 3, iconSize: 48, spacing: 4, margin: 10, bottomGap: 0 },
        { id: "t1", enabled: true, autoHide: false, mode: "taskbar", borderEnabled: true, borderThickness: 2, iconSize: 40, spacing: 4, margin: 12, bottomGap: 8 }
    ]);

    assert.equal(Clearance.configuredDockReservationDp(floating, false, false), 64);
    assert.equal(Clearance.configuredDockReservationDp(floating, false, true), 56);
    assert.equal(Clearance.configuredDockReservationDp(bordered2, false, false), 66);
    assert.equal(Clearance.configuredDockReservationDp(bordered2, false, true), 56);
    assert.equal(Clearance.configuredDockReservationDp(bordered0, false, false), 63);
    assert.equal(Clearance.configuredDockReservationDp(borderedNeg, false, false), 63);
    assert.equal(Clearance.configuredDockReservationDp(notch, true, false), 56);
    assert.equal(Clearance.configuredDockReservationDp(taskbar, false, false), 48);
    assert.equal(Clearance.configuredDockReservationDp(taskbar, false, true), 48);
});

test("configuredDockReservationDp guards NaN/Infinity margin, borderThickness, and bottomGap", () => {
    const Clearance = loadScript(new URL("../Common/NotificationDockClearance.js", import.meta.url));
    const config = {
        enabled: true,
        mode: "compact",
        iconSize: 48,
        spacing: 4,
        margin: Number.NaN,
        borderEnabled: true,
        borderThickness: Number.NaN,
        bottomGap: Number.POSITIVE_INFINITY
    };
    assert.equal(Clearance.configuredDockReservationDp(config, false, false), 58);
});

test("dockEdgeMarginPx distinguishes floating, frame-thickness floating, connected-frame, overlay, and NaN inputs at HiDPI", () => {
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

    assert.equal(Clearance.dockEdgeMarginPx({
        config: { enabled: true, iconSize: 1, spacing: 0 },
        usesNotch: false,
        px: () => 0
    }), 0);

    assert.equal(Clearance.dockEdgeMarginPx({
        config: dock,
        usesNotch: false,
        px: () => Number.NaN,
        popupDistance: Number.NaN
    }), 0);
});

test("toastEdgeInsetPx clears bar, island, dock+frame, and shadow padding with malformed input guards", () => {
    const Clearance = loadScript(new URL("../Common/NotificationDockClearance.js", import.meta.url));

    assert.equal(Clearance.toastEdgeInsetPx({
        minMargin: 12,
        barOffset: 0,
        islandOffset: 0,
        islandGap: 8,
        dockOffset: 0,
        frameOffset: 0,
        renderPadding: 20,
        shadowEnabled: true
    }), 12);

    assert.equal(Clearance.toastEdgeInsetPx({
        minMargin: 12,
        barOffset: 40,
        islandOffset: 52,
        islandGap: 8,
        dockOffset: 0,
        frameOffset: 0,
        renderPadding: 20,
        shadowEnabled: true
    }), 60);

    assert.equal(Clearance.toastEdgeInsetPx({
        minMargin: 12,
        barOffset: 40,
        islandOffset: 0,
        islandGap: 8,
        dockOffset: 60,
        frameOffset: 10,
        renderPadding: 24,
        shadowEnabled: true
    }), 94);

    assert.equal(Clearance.toastEdgeInsetPx({
        minMargin: 12,
        barOffset: 40,
        islandOffset: 0,
        islandGap: 8,
        dockOffset: 60,
        frameOffset: 10,
        renderPadding: 24,
        shadowEnabled: false
    }), 82);

    assert.equal(Clearance.toastEdgeInsetPx({
        minMargin: Number.NaN,
        barOffset: -5,
        islandOffset: Number.POSITIVE_INFINITY,
        islandGap: Number.NaN,
        dockOffset: -10,
        frameOffset: null,
        renderPadding: Number.NaN,
        shadowEnabled: true
    }), 0);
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

test("SettingsData.dockConfiguredReservationForEdge includes floating borders while dockReservationForEdge stays unchanged", () => {
    const Clearance = loadScript(new URL("../Common/NotificationDockClearance.js", import.meta.url));
    const DockConfig = loadScript(new URL("../Common/settings/DockConfig.js", import.meta.url));
    const source = readFileSync(new URL("../Common/SettingsData.qml", import.meta.url), "utf8");
    const code = source.slice(source.indexOf("    function dockUsesNotch("), source.indexOf("    function _screensCoveredBy("));
    const settings = vm.createContext({ DockConfig, framed: [], connected: [], dock: null });
    settings.CompositorService = {
        supportsSmartDock: true,
        frameWindowVisibleForScreen: screen => settings.framed.includes(screen),
        usesConnectedFrameChromeForScreen: screen => settings.connected.includes(screen)
    };
    settings.dockConfigForScreenEdge = (screen, side) => side === "top" ? settings.dock : null;
    vm.runInContext(code, settings);

    const [borderedPersistent, borderedAutoHide] = DockConfig.normalize([
        { id: "p", enabled: true, autoHide: false, smartAutoHide: false, position: 0, mode: "compact", borderEnabled: true, borderThickness: 2, iconSize: 48, spacing: 4, margin: 6, bottomGap: 0 },
        { id: "a", enabled: true, autoHide: true, smartAutoHide: false, position: 0, mode: "compact", borderEnabled: true, borderThickness: 2, iconSize: 48, spacing: 4, margin: 6, bottomGap: 0 }
    ]);

    settings.dock = borderedPersistent;
    assert.equal(settings.dockReservationForEdge("eDP-1", "top"), 62);
    assert.equal(settings.dockConfiguredReservationForEdge("eDP-1", "top"), 66);
    assert.equal(settings.dockConfiguredReservationForEdge("eDP-1", "top"), Clearance.configuredDockReservationDp(borderedPersistent, false, false));

    settings.dock = borderedAutoHide;
    assert.equal(settings.dockReservationForEdge("eDP-1", "top"), 0);
    assert.equal(settings.dockConfiguredReservationForEdge("eDP-1", "top"), 66);

    const nullBt = Object.assign({}, borderedPersistent, { borderThickness: null });
    const undefBt = Object.assign({}, borderedPersistent, { borderThickness: undefined });
    settings.dock = nullBt;
    assert.equal(settings.dockConfiguredReservationForEdge("eDP-1", "top"), 64);
    assert.equal(Clearance.configuredDockReservationDp(nullBt, false, false), 64);
    settings.dock = undefBt;
    assert.equal(settings.dockConfiguredReservationForEdge("eDP-1", "top"), 64);
    assert.equal(Clearance.configuredDockReservationDp(undefBt, false, false), 64);
});

test("DockConfig.configuredBorderPadding handles thickness bounds, NaN, notch, and disabled borders", () => {
    const DockConfig = loadScript(new URL("../Common/settings/DockConfig.js", import.meta.url));

    assert.equal(DockConfig.configuredBorderPadding({ borderEnabled: true, borderThickness: 2 }, false), 4);
    assert.equal(DockConfig.configuredBorderPadding({ borderEnabled: true, borderThickness: 0 }, false), 1);
    assert.equal(DockConfig.configuredBorderPadding({ borderEnabled: true, borderThickness: -5 }, false), 1);
    assert.equal(DockConfig.configuredBorderPadding({ borderEnabled: true, borderThickness: Number.NaN }, false), 2);
    assert.equal(DockConfig.configuredBorderPadding({ borderEnabled: true, borderThickness: 2 }, true), 0);
    assert.equal(DockConfig.configuredBorderPadding({ borderEnabled: false, borderThickness: 2 }, false), 0);
});

test("dockEdgeMarginPx preserves fractional 1/dpr values from Theme.px", () => {
    const Clearance = loadScript(new URL("../Common/NotificationDockClearance.js", import.meta.url));
    const dock = {
        enabled: true,
        mode: "compact",
        useOverlayLayer: false,
        iconSize: 45,
        spacing: 5,
        margin: 0,
        bottomGap: 0,
        borderEnabled: false,
        borderThickness: 1
    };
    assert.equal(Clearance.dockEdgeMarginPx({
        config: dock,
        usesNotch: false,
        px: v => Math.round(v * 1.25) / 1.25,
        popupDistance: 0,
        frameVisible: false,
        connectedFrameMode: false
    }), 55.2);
});
