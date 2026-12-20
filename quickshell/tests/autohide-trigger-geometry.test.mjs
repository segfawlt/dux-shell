import assert from "node:assert/strict";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

test("DockConfig.normalize clamps, rounds, and falls back invalid autoHideTriggerSize values", () => {
    const DockConfig = loadScript(new URL("../Common/settings/DockConfig.js", import.meta.url));

    const normalized = DockConfig.normalize([
        { id: "d_low", autoHideTriggerSize: -4 },
        { id: "d_high", autoHideTriggerSize: 80 },
        { id: "d_frac", autoHideTriggerSize: 7.6 },
        { id: "d_nan", autoHideTriggerSize: "wide" }
    ]);
    assert.equal(normalized[0].autoHideTriggerSize, 1);
    assert.equal(normalized[1].autoHideTriggerSize, 24);
    assert.equal(normalized[2].autoHideTriggerSize, 8);
    assert.equal(normalized[3].autoHideTriggerSize, 1);
});

test("edgeStripRect builds inward detection boxes flush against all four screen edges", () => {
    const Geom = loadScript(new URL("../Common/AutoHideTriggerGeometry.js", import.meta.url));

    const topBar = Geom.edgeStripRect({
        screenWidth: 2560,
        screenHeight: 1440,
        side: "top",
        spanStart: 48,
        spanSize: 2464,
        triggerPx: 10,
        maxThickness: 36
    });
    assert.deepEqual({ ...topBar }, { side: "top", x: 48, y: 0, width: 2464, height: 10 });

    const bottomCompactDock = Geom.edgeStripRect({
        screenWidth: 1920,
        screenHeight: 1080,
        side: "bottom",
        spanStart: 752,
        spanSize: 416,
        triggerPx: 14,
        maxThickness: 66
    });
    assert.deepEqual({ ...bottomCompactDock }, { side: "bottom", x: 752, y: 1066, width: 416, height: 14 });

    const leftBar = Geom.edgeStripRect({
        screenWidth: 1920,
        screenHeight: 1080,
        side: "left",
        spanStart: 0,
        spanSize: 1080,
        triggerPx: 8,
        maxThickness: 34
    });
    assert.deepEqual({ ...leftBar }, { side: "left", x: 0, y: 0, width: 8, height: 1080 });

    const rightClamped = Geom.edgeStripRect({
        screenWidth: 1920,
        screenHeight: 1080,
        side: "right",
        spanStart: 120,
        spanSize: 840,
        triggerPx: 24,
        maxThickness: 18
    });
    assert.deepEqual({ ...rightClamped }, { side: "right", x: 1902, y: 120, width: 18, height: 840 });
});

test("pickPreviewScreen targets the current screen when covered and falls back to the surface display otherwise", () => {
    const Geom = loadScript(new URL("../Common/AutoHideTriggerGeometry.js", import.meta.url));

    assert.equal(
        Geom.pickPreviewScreen("DP-2", { "DP-1": {}, "DP-2": {} }, ["DP-1", "DP-2"], ["DP-1", "DP-2"]),
        "DP-2"
    );
    assert.equal(
        Geom.pickPreviewScreen("DP-1", { "DP-2": {} }, ["DP-2"], ["DP-1", "DP-2"]),
        "DP-2"
    );
    assert.equal(
        Geom.pickPreviewScreen("DP-1", {}, [], ["DP-1", "DP-2"]),
        "DP-1"
    );
});

test("property invariant: edgeStripRect always stays within screen bounds, hugs its edge, and grows monotonically", () => {
    const Geom = loadScript(new URL("../Common/AutoHideTriggerGeometry.js", import.meta.url));
    const sides = ["top", "bottom", "left", "right"];

    let seed = 0x51ed270b;
    const nextRand = () => {
        seed ^= seed << 13;
        seed ^= seed >>> 17;
        seed ^= seed << 5;
        return (seed >>> 0) / 0x100000000;
    };

    for (let i = 0; i < 400; i++) {
        const screenWidth = 320 + Math.floor(nextRand() * 3520);
        const screenHeight = 240 + Math.floor(nextRand() * 1920);
        const side = sides[Math.floor(nextRand() * sides.length)];
        const isVertical = side === "left" || side === "right";
        const along = isVertical ? screenHeight : screenWidth;
        const spanStart = Math.floor(nextRand() * (along - 40));
        const spanSize = 20 + Math.floor(nextRand() * (along - spanStart));
        const maxThickness = 12 + Math.floor(nextRand() * 64);
        const p1 = Math.floor(nextRand() * 30) - 3;
        const p2 = p1 + Math.floor(nextRand() * 12);

        const r1 = Geom.edgeStripRect({ screenWidth, screenHeight, side, spanStart, spanSize, triggerPx: p1, maxThickness });
        const r2 = Geom.edgeStripRect({ screenWidth, screenHeight, side, spanStart, spanSize, triggerPx: p2, maxThickness });

        for (const r of [r1, r2]) {
            assert.ok(r.x >= 0 && r.y >= 0);
            assert.ok(r.width > 0 && r.height > 0);
            assert.ok(r.x + r.width <= screenWidth);
            assert.ok(r.y + r.height <= screenHeight);
            if (side === "top") assert.equal(r.y, 0);
            if (side === "bottom") assert.equal(r.y + r.height, screenHeight);
            if (side === "left") assert.equal(r.x, 0);
            if (side === "right") assert.equal(r.x + r.width, screenWidth);
        }

        const t1 = isVertical ? r1.width : r1.height;
        const t2 = isVertical ? r2.width : r2.height;
        assert.ok(t2 >= t1);
        assert.ok(t1 >= 1 && t2 <= Math.min(24, maxThickness));
    }
});

test("pickPreviewScreen and fallbackSpan ignore prototype keys and clamp zero percent barLengthValue", () => {
    const Geom = loadScript(new URL("../Common/AutoHideTriggerGeometry.js", import.meta.url));

    assert.equal(Geom.pickPreviewScreen("toString", {}, ["DP-1"], ["DP-1"]), "DP-1");
    assert.equal(Geom.pickPreviewScreen("constructor", {}, ["DP-2"], ["DP-1", "DP-2"]), "DP-2");
    assert.deepEqual({ ...Geom.fallbackSpan({ barLengthMode: "percent", barLengthValue: 0 }, 1000) }, { spanStart: 450, spanSize: 100 });
});
