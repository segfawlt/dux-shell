import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import vm from "node:vm";
import { loadScript } from "./qml-script.mjs";

const Avoid = loadScript(new URL("../Common/OverlayAvoidance.js", import.meta.url));
const SurfaceGeometry = loadScript(new URL("../Common/ConnectedSurfaceGeometry.js", import.meta.url));

function plain(obj) {
    return Object.assign({}, obj);
}

function rectsOverlap(a, b) {
    return Avoid.rangesOverlap(a.x, a.width, b.x, b.width) && Avoid.rangesOverlap(a.y, a.height, b.y, b.height);
}

test("rangesOverlap enforces strict open intervals and rejects non-positive or non-finite values", () => {
    assert.equal(Avoid.rangesOverlap(0, 10, 10, 10), false);
    assert.equal(Avoid.rangesOverlap(0, 10, 9.9, 10), true);
    assert.equal(Avoid.rangesOverlap(0, 0, 0, 10), false);
    assert.equal(Avoid.rangesOverlap(5, -2, 0, 10), false);
    assert.equal(Avoid.rangesOverlap(Number.NaN, 10, 0, 10), false);
    assert.equal(Avoid.rangesOverlap(0, 10, 5, Number.POSITIVE_INFINITY), false);
});

test("popoutObstacleRect expands both aligned* and x/y metrics by positive overflows", () => {
    assert.deepEqual(plain(Avoid.popoutObstacleRect(null)), { x: 0, y: 0, width: 0, height: 0 });
    assert.deepEqual(plain(Avoid.popoutObstacleRect({ alignedX: 100, alignedY: 40, alignedWidth: 0, alignedHeight: 200, bottomOverflow: 20 })), { x: 0, y: 0, width: 0, height: 0 });
    assert.deepEqual(plain(Avoid.popoutObstacleRect({
        alignedX: 100,
        alignedY: 40,
        alignedWidth: 300,
        alignedHeight: 200,
        leftOverflow: 10,
        rightOverflow: -5,
        topOverflow: 8,
        sideTopOverflow: 20,
        bottomOverflow: 12,
        sideBottomOverflow: 30
    })), { x: 90, y: 12, width: 310, height: 270 });
});

test("toastAvoidedYPx shifts Toast below overlapping top OSD and clamps against bottom chrome inset", () => {
    assert.equal(Avoid.toastAvoidedYPx({
        baseY: 44,
        toastX: 800,
        toastWidth: 320,
        toastHeight: 56,
        osdRect: { x: 860, y: 44, width: 200, height: 52 },
        gap: 12,
        screenHeight: 1080,
        bottomInset: 48
    }), 108);

    assert.equal(Avoid.toastAvoidedYPx({
        baseY: 44,
        toastX: 800,
        toastWidth: 320,
        toastHeight: 56,
        osdRect: { x: 40, y: 44, width: 200, height: 52 },
        gap: 12,
        screenHeight: 1080,
        bottomInset: 48
    }), 44);

    assert.equal(Avoid.toastAvoidedYPx({
        baseY: 44,
        toastX: 800,
        toastWidth: 320,
        toastHeight: 56,
        osdRects: [
            { x: 860, y: 108, width: 200, height: 52 },
            { x: 860, y: 44, width: 200, height: 52 }
        ],
        gap: 12,
        screenHeight: 1080,
        bottomInset: 48
    }), 172);

    assert.equal(Avoid.toastAvoidedYPx({
        baseY: 44,
        toastX: 800,
        toastWidth: 320,
        toastHeight: 56,
        osdRect: { x: 860, y: 44, width: 200, height: 940 },
        gap: 12,
        screenHeight: 1080,
        bottomInset: 48
    }), 976);

    assert.equal(Avoid.toastAvoidedYPx({
        baseY: 44,
        toastX: 800,
        toastWidth: 320,
        toastHeight: 56,
        osdRect: { x: 860, y: 44, width: 200, height: 990 },
        gap: 12,
        screenHeight: 1080,
        bottomInset: 48
    }), 44);
});

test("IdleSurfaces.avoidRectFor returns registered surface activeAvoidRect and zero rect when unregistered", () => {
    const source = readFileSync(new URL("../Common/IdleSurfaces.qml", import.meta.url), "utf8");
    const body = source.slice(source.indexOf("{" ) + 1, source.lastIndexOf("}")).replace("property var surfaces:", "var surfaces =");
    const ctx = vm.createContext({
        Qt: { rect: (x, y, width, height) => ({ x, y, width, height }) }
    });
    vm.runInContext(body, ctx);

    assert.deepEqual(plain(ctx.avoidRectFor("osd", "eDP-1")), { x: 0, y: 0, width: 0, height: 0 });
    const osdSurface = { activeAvoidRect: { x: 810, y: 44, width: 300, height: 56 } };
    ctx.register("osd", "eDP-1", osdSurface);
    assert.deepEqual(plain(ctx.avoidRectFor("osd", "eDP-1")), { x: 810, y: 44, width: 300, height: 56 });
    assert.deepEqual(plain(ctx.avoidRectFor("osd", "DP-2")), { x: 0, y: 0, width: 0, height: 0 });
    ctx.unregister("osd", "eDP-1", osdSurface);
    assert.deepEqual(plain(ctx.avoidRectFor("osd", "eDP-1")), { x: 0, y: 0, width: 0, height: 0 });
});

test("resolveStackAvoidance chains DOSD -> Toast -> NotificationPopup and accounts for topMargin on top and bottom anchors", () => {
    const topChained = Avoid.resolveStackAvoidance({
        anchorsTop: true,
        stackLeft: false,
        stackCentered: true,
        notifBarSide: "top",
        x: 780,
        width: 360,
        height: 180,
        edgeBase: 44,
        topMargin: 10,
        screenWidth: 1920,
        screenHeight: 1080,
        leftMargin: 12,
        rightMargin: 12,
        farEdgeInset: 44,
        popupDistance: 12,
        connectedMode: true,
        connectedCornerPx: 10,
        connectedSurfaceRadius: 8,
        frameCloseGaps: true,
        heldBeside: false,
        obstacles: [
            { x: 860, y: 44, width: 200, height: 52, seamEligible: false },
            { x: 800, y: 108, width: 320, height: 56, seamEligible: false }
        ]
    });
    assert.deepEqual(plain(topChained), { offset: 132, seam: false, edge: 0, dx: 0 });

    const bottomRaised = Avoid.resolveStackAvoidance({
        anchorsTop: false,
        stackLeft: false,
        stackCentered: false,
        notifBarSide: "right",
        x: 1548,
        width: 360,
        height: 140,
        edgeBase: 44,
        topMargin: 8,
        screenWidth: 1920,
        screenHeight: 1080,
        leftMargin: 12,
        rightMargin: 12,
        farEdgeInset: 44,
        popupDistance: 12,
        connectedMode: false,
        connectedCornerPx: 0,
        connectedSurfaceRadius: 0,
        frameCloseGaps: false,
        heldBeside: false,
        obstacles: [
            { x: 1600, y: 960, width: 280, height: 68, seamEligible: false }
        ]
    });
    assert.deepEqual(plain(bottomRaised), { offset: 80, seam: false, edge: 0, dx: 0 });
});

test("resolveStackAvoidance grants connected seam on top, bottom, and side-bar popouts and revokes seam when chained", () => {
    const bottomSeam = Avoid.resolveStackAvoidance({
        anchorsTop: false,
        stackLeft: false,
        stackCentered: true,
        notifBarSide: "bottom",
        x: 780,
        width: 360,
        height: 120,
        edgeBase: 40,
        topMargin: 0,
        screenWidth: 1920,
        screenHeight: 1080,
        leftMargin: 12,
        rightMargin: 12,
        farEdgeInset: 12,
        popupDistance: 12,
        connectedMode: true,
        connectedCornerPx: 10,
        connectedSurfaceRadius: 8,
        frameCloseGaps: true,
        heldBeside: false,
        obstacles: [
            { x: 720, y: 890, width: 480, height: 150, seamEligible: true }
        ]
    });
    assert.deepEqual(plain(bottomSeam), { offset: 150, seam: true, edge: 890, dx: 0 });

    const sideBarSeam = Avoid.resolveStackAvoidance({
        anchorsTop: true,
        stackLeft: true,
        stackCentered: false,
        notifBarSide: "left",
        x: 40,
        width: 360,
        height: 200,
        edgeBase: 40,
        topMargin: 0,
        screenWidth: 1920,
        screenHeight: 1080,
        leftMargin: 40,
        rightMargin: 12,
        farEdgeInset: 12,
        popupDistance: 12,
        connectedMode: true,
        connectedCornerPx: 10,
        connectedSurfaceRadius: 8,
        frameCloseGaps: true,
        heldBeside: false,
        obstacles: [
            { x: 40, y: 80, width: 420, height: 180, seamEligible: true }
        ]
    });
    assert.deepEqual(plain(sideBarSeam), { offset: 220, seam: true, edge: 260, dx: 0 });

    const chainedRevokesSeam = Avoid.resolveStackAvoidance({
        anchorsTop: false,
        stackLeft: false,
        stackCentered: true,
        notifBarSide: "bottom",
        x: 780,
        width: 360,
        height: 120,
        edgeBase: 40,
        topMargin: 0,
        screenWidth: 1920,
        screenHeight: 1080,
        leftMargin: 12,
        rightMargin: 12,
        farEdgeInset: 12,
        popupDistance: 12,
        connectedMode: true,
        connectedCornerPx: 10,
        connectedSurfaceRadius: 8,
        frameCloseGaps: true,
        heldBeside: false,
        obstacles: [
            { x: 720, y: 890, width: 480, height: 150, seamEligible: true },
            { x: 800, y: 820, width: 300, height: 80, seamEligible: false }
        ]
    });
    assert.deepEqual(plain(chainedRevokesSeam), { offset: 242, seam: false, edge: 0, dx: 0 });
});

test("resolveStackAvoidance shifts horizontally across multi-obstacle clusters without outward shift or secondary collision", () => {
    const clusterShift = Avoid.resolveStackAvoidance({
        anchorsTop: false,
        stackLeft: false,
        stackCentered: false,
        notifBarSide: "right",
        x: 1540,
        width: 360,
        height: 500,
        edgeBase: 40,
        topMargin: 0,
        screenWidth: 1920,
        screenHeight: 1080,
        leftMargin: 12,
        rightMargin: 20,
        farEdgeInset: 44,
        popupDistance: 12,
        connectedMode: false,
        connectedCornerPx: 0,
        connectedSurfaceRadius: 0,
        frameCloseGaps: false,
        heldBeside: false,
        obstacles: [
            { x: 1500, y: 400, width: 400, height: 640, seamEligible: false },
            { x: 1100, y: 600, width: 100, height: 200, seamEligible: false }
        ]
    });
    assert.deepEqual(plain(clusterShift), { offset: 0, seam: false, edge: 0, dx: -812 });
});

test("property invariant: 300 seeded scenarios across all 6 notification x 8 OSD positions never overlap when avoided", () => {
    let seed = 0x5f3759df;
    const rand = () => {
        seed = (seed * 1664525 + 1013904223) >>> 0;
        return seed / 0x100000000;
    };

    const notifPositions = [
        { anchorsTop: true, stackLeft: false, stackCentered: true, notifBarSide: "top", x: 780 },
        { anchorsTop: true, stackLeft: false, stackCentered: false, notifBarSide: "right", x: 1548 },
        { anchorsTop: true, stackLeft: true, stackCentered: false, notifBarSide: "left", x: 12 },
        { anchorsTop: false, stackLeft: false, stackCentered: true, notifBarSide: "bottom", x: 780 },
        { anchorsTop: false, stackLeft: false, stackCentered: false, notifBarSide: "right", x: 1548 },
        { anchorsTop: false, stackLeft: true, stackCentered: false, notifBarSide: "left", x: 12 }
    ];

    const osdPositions = [
        { x: 1620, y: 48 }, { x: 12, y: 48 }, { x: 810, y: 48 },
        { x: 1620, y: 940 }, { x: 12, y: 940 }, { x: 810, y: 940 },
        { x: 12, y: 490 }, { x: 1620, y: 490 }
    ];

    const screenWidth = 1920;
    const screenHeight = 1080;

    for (let i = 0; i < 300; i++) {
        const np = notifPositions[i % notifPositions.length];
        const op = osdPositions[Math.floor(i / notifPositions.length) % osdPositions.length];
        const expanded = (i % 3) === 0;
        const osd = {
            x: op.x,
            y: expanded ? Math.max(48, op.y - 120) : op.y,
            width: expanded ? 360 : 280,
            height: expanded ? 260 : 72,
            seamEligible: false
        };
        const baseToastY = 48;
        const toastY = Avoid.toastAvoidedYPx({
            baseY: baseToastY,
            toastX: 800,
            toastWidth: 320,
            toastHeight: 56,
            osdRect: osd,
            gap: 12,
            screenHeight: screenHeight,
            bottomInset: 24
        });
        const toast = { x: 800, y: toastY, width: 320, height: 56, seamEligible: false };
        if (toastY + 56 <= screenHeight - 24 && osd.y + osd.height + 12 + 56 <= screenHeight - 24)
            assert.equal(rectsOverlap(toast, osd), false, `case ${i} toast overlapped osd`);

        const popout = Avoid.popoutObstacleRect({
            alignedX: np.x + Math.floor(rand() * 20) - 10,
            alignedY: np.anchorsTop ? 40 : 820,
            alignedWidth: 340,
            alignedHeight: 220,
            leftOverflow: Math.floor(rand() * 12),
            rightOverflow: Math.floor(rand() * 12),
            topOverflow: Math.floor(rand() * 10),
            bottomOverflow: Math.floor(rand() * 10),
            sideTopOverflow: Math.floor(rand() * 8),
            sideBottomOverflow: Math.floor(rand() * 8)
        });
        popout.seamEligible = (i % 2) === 0;

        const stackHeight = 100 + Math.floor(rand() * 240);
        const stackWidth = 360;
        const edgeBase = 40;
        const topMargin = (i % 7 === 0) ? 8 : 0;
        const farEdgeInset = 24;
        const res = Avoid.resolveStackAvoidance({
            anchorsTop: np.anchorsTop,
            stackLeft: np.stackLeft,
            stackCentered: np.stackCentered,
            notifBarSide: np.notifBarSide,
            x: np.x,
            width: stackWidth,
            height: stackHeight,
            edgeBase: edgeBase,
            topMargin: topMargin,
            screenWidth: screenWidth,
            screenHeight: screenHeight,
            leftMargin: 12,
            rightMargin: 12,
            farEdgeInset: farEdgeInset,
            popupDistance: 12,
            connectedMode: (i % 4) === 0,
            connectedCornerPx: 10,
            connectedSurfaceRadius: 8,
            frameCloseGaps: (i % 5) === 0,
            heldBeside: (i % 11) === 0,
            obstacles: [popout, osd, toast]
        });

        const finalX = np.x + res.dx;
        const finalY = np.anchorsTop
            ? (edgeBase + topMargin + res.offset)
            : (screenHeight - edgeBase - topMargin - res.offset - stackHeight);
        const placed = { x: finalX, y: finalY, width: stackWidth, height: stackHeight };

        assert.ok(finalX >= 12 && finalX + stackWidth <= screenWidth - 12, `case ${i} out of horizontal bounds`);
        if (!np.stackCentered) {
            if (np.stackLeft)
                assert.ok(res.dx >= 0, `case ${i} left stack shifted outward`);
            else
                assert.ok(res.dx <= 0, `case ${i} right stack shifted outward`);
        }
        assert.ok(finalY >= farEdgeInset || np.anchorsTop, `case ${i} violated top farEdgeInset`);
        assert.ok(finalY + stackHeight <= screenHeight - farEdgeInset || !np.anchorsTop, `case ${i} violated bottom farEdgeInset`);
        for (const obs of [popout, osd, toast])
            assert.equal(rectsOverlap(placed, obs), false, `case ${i} overlapped obstacle ${JSON.stringify(obs)} with ${JSON.stringify(placed)}`);
        if (res.seam) {
            assert.equal(res.dx, 0);
            assert.ok(res.edge > 0);
        }
    }
});

test("non-finite coordinates and fractional seam edges stay sub-pixel exact", () => {
    assert.deepEqual(plain(Avoid.popoutObstacleRect({
        alignedX: Number.NaN,
        alignedY: 40,
        alignedWidth: 300,
        alignedHeight: 200
    })), { x: 0, y: 0, width: 0, height: 0 });

    assert.deepEqual(plain(Avoid.resolveStackAvoidance({
        anchorsTop: true,
        stackLeft: true,
        stackCentered: false,
        notifBarSide: "left",
        x: Number.NaN,
        width: 360,
        height: 120,
        edgeBase: 40,
        topMargin: 0,
        screenWidth: 1920,
        screenHeight: 1080,
        leftMargin: 12,
        rightMargin: 12,
        farEdgeInset: 24,
        popupDistance: 12,
        obstacles: [{ x: 0, y: 40, width: 400, height: 120, seamEligible: false }]
    })), { offset: 0, seam: false, edge: 0, dx: 0 });

    const seamRes = Avoid.resolveStackAvoidance({
        anchorsTop: true,
        stackLeft: false,
        stackCentered: true,
        notifBarSide: "top",
        x: 780,
        width: 360,
        height: 140,
        edgeBase: 40,
        topMargin: 0,
        screenWidth: 1920,
        screenHeight: 1080,
        leftMargin: 12,
        rightMargin: 12,
        farEdgeInset: 24,
        popupDistance: 12,
        connectedMode: true,
        connectedCornerPx: 10,
        connectedSurfaceRadius: 8,
        frameCloseGaps: true,
        heldBeside: false,
        obstacles: [{ x: 740, y: 40, width: 440, height: 120.4, seamEligible: true }]
    });
    assert.deepEqual(plain(seamRes), { offset: 120, seam: true, edge: 160, dx: 0 });
});

test("SurfaceGeometry.isNotifNearFused fuses detached seam corners on top and bottom bars and rejects malformed inputs", () => {
    const base = {
        detached: true,
        barSide: "bottom",
        popoutVisible: true,
        popoutScreenName: "eDP-1",
        screenName: "eDP-1",
        popoutBody: { x: 740, y: 820, width: 440, height: 220 },
        notifBody: { x: 780, y: 620, width: 360, height: 200 },
        connectorRadius: 10,
        surfaceRadius: 8
    };

    assert.equal(SurfaceGeometry.isNotifNearFused(Object.assign({}, base, { placement: "left" })), true);
    assert.equal(SurfaceGeometry.isNotifNearFused(Object.assign({}, base, { placement: "right" })), true);

    const topBar = Object.assign({}, base, {
        barSide: "top",
        popoutBody: { x: 740, y: 40, width: 440, height: 220 },
        notifBody: { x: 780, y: 260, width: 360, height: 200 }
    });
    assert.equal(SurfaceGeometry.isNotifNearFused(Object.assign({}, topBar, { placement: "left" })), true);
    assert.equal(SurfaceGeometry.isNotifNearFused(Object.assign({}, topBar, { placement: "right" })), true);

    assert.equal(SurfaceGeometry.isNotifNearFused(Object.assign({}, base, { barSide: "right", placement: "left" })), false);
    assert.equal(SurfaceGeometry.isNotifNearFused(Object.assign({}, base, { detached: false, barSide: "right" })), true);
    assert.equal(SurfaceGeometry.isNotifNearFused(Object.assign({}, base, {
        popoutBody: { x: Number.POSITIVE_INFINITY, y: 820, width: 440, height: 220 }
    })), false);
    assert.equal(SurfaceGeometry.isNotifNearFused(Object.assign({}, base, {
        notifBody: { x: true, y: 620, width: 360, height: 200 }
    })), false);
});

test("resolveStackAvoidance maintains vertical popupDistance buffer when dodging horizontally past adjacent OSD", () => {
    const res = Avoid.resolveStackAvoidance({
        anchorsTop: true,
        stackLeft: false,
        stackCentered: false,
        notifBarSide: "right",
        x: 1548,
        width: 360,
        height: 220,
        edgeBase: 48,
        topMargin: 48,
        screenWidth: 1920,
        screenHeight: 1080,
        leftMargin: 12,
        rightMargin: 12,
        farEdgeInset: 48,
        popupDistance: 12,
        obstacles: [
            { x: 1500, y: 96, width: 400, height: 900, seamEligible: false },
            { x: 860, y: 48, width: 300, height: 48, seamEligible: false }
        ]
    });
    assert.deepEqual(plain(res), { offset: 0, seam: false, edge: 0, dx: -1060 });
});

test("resolveStackAvoidance clamps vertical shift on constrained screens when clamping reduces overlap", () => {
    const topClamped = Avoid.resolveStackAvoidance({
        anchorsTop: true,
        stackLeft: false,
        stackCentered: false,
        notifBarSide: "right",
        x: 340,
        width: 1014,
        height: 500,
        edgeBase: 48,
        topMargin: 0,
        screenWidth: 1366,
        screenHeight: 768,
        leftMargin: 12,
        rightMargin: 12,
        farEdgeInset: 48,
        popupDistance: 12,
        obstacles: [{ x: 400, y: 48, width: 400, height: 220, seamEligible: false }]
    });
    assert.deepEqual(plain(topClamped), { offset: 172, seam: false, edge: 0, dx: 0 });

    const bottomClamped = Avoid.resolveStackAvoidance({
        anchorsTop: false,
        stackLeft: false,
        stackCentered: false,
        notifBarSide: "right",
        x: 340,
        width: 1014,
        height: 500,
        edgeBase: 48,
        topMargin: 0,
        screenWidth: 1366,
        screenHeight: 768,
        leftMargin: 12,
        rightMargin: 12,
        farEdgeInset: 48,
        popupDistance: 12,
        obstacles: [{ x: 400, y: 500, width: 400, height: 220, seamEligible: false }]
    });
    assert.deepEqual(plain(bottomClamped), { offset: 172, seam: false, edge: 0, dx: 0 });

    const fullSpanUnimproved = Avoid.resolveStackAvoidance({
        anchorsTop: true,
        stackLeft: false,
        stackCentered: false,
        notifBarSide: "right",
        x: 340,
        width: 1014,
        height: 500,
        edgeBase: 48,
        topMargin: 0,
        screenWidth: 1366,
        screenHeight: 768,
        leftMargin: 12,
        rightMargin: 12,
        farEdgeInset: 48,
        popupDistance: 12,
        obstacles: [{ x: 0, y: 0, width: 1366, height: 768, seamEligible: false }]
    });
    assert.deepEqual(plain(fullSpanUnimproved), { offset: 0, seam: false, edge: 0, dx: 0 });
});

test("OSDManager replaces active OSD atomically before hide, guards re-entrant callbacks, and prunes disconnected screens", () => {
    const source = readFileSync(new URL("../Common/OSDManager.qml", import.meta.url), "utf8");
    const timerBody = source.slice(
        source.indexOf("onTriggered: {") + "onTriggered: {".length,
        source.indexOf("        }\n    }\n    Connections")
    );
    const fnBody = source.slice(source.indexOf("    function showOSD("), source.lastIndexOf("}"));
    const ctx = vm.createContext({
        Object,
        Quickshell: { screens: [{ name: "eDP-1" }, { name: "DP-2" }] },
        currentOSDsByScreen: {},
        writes: 0
    });
    Object.defineProperty(ctx, "osdManager", {
        value: {
            get currentOSDsByScreen() { return ctx.currentOSDsByScreen; },
            set currentOSDsByScreen(v) { ctx.writes++; ctx.currentOSDsByScreen = v; }
        }
    });
    vm.runInContext(`${fnBody}
function pruneScreens() { ${timerBody} }`, ctx);

    let osdB;
    const osdA = {
        screen: { name: "eDP-1" },
        hide() {
            ctx.hideOSD(osdA);
        }
    };
    osdB = {
        screen: { name: "eDP-1" },
        hide() {}
    };

    ctx.showOSD(osdA);
    assert.equal(ctx.currentOSDsByScreen["eDP-1"], osdA);

    ctx.showOSD(osdB);
    assert.equal(ctx.currentOSDsByScreen["eDP-1"], osdB);

    ctx.hideOSD(osdA);
    assert.equal(ctx.currentOSDsByScreen["eDP-1"], osdB);

    const osdC = { screen: { name: "eDP-1" }, hide() {} };
    osdB.hide = () => { ctx.showOSD(osdC); };
    const osdMid = { screen: { name: "eDP-1" }, hide() {} };
    ctx.showOSD(osdMid);
    assert.equal(ctx.currentOSDsByScreen["eDP-1"], osdC);

    const dp2Osd = { screen: { name: "DP-2" }, hide() {} };
    ctx.showOSD(dp2Osd);
    ctx.Quickshell.screens = [{ name: "eDP-1" }];
    ctx.pruneScreens();
    assert.equal(Object.prototype.hasOwnProperty.call(ctx.currentOSDsByScreen, "DP-2"), false);
    assert.equal(ctx.currentOSDsByScreen["eDP-1"], osdC);

    ctx.hideOSD(osdC);
    assert.equal(Object.prototype.hasOwnProperty.call(ctx.currentOSDsByScreen, "eDP-1"), false);
});
