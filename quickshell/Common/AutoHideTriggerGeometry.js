.pragma library

var MIN_PX = 1;
var MAX_PX = 24;
var DEFAULT_PX = 1;
var EDGES = ["top", "bottom", "left", "right"];

function hasOwn(obj, key) {
    return !!obj && typeof key === "string" && key !== "__proto__" && Object.prototype.hasOwnProperty.call(obj, key);
}

function finiteOr(value, fallback) {
    const num = Number(value);
    return Number.isFinite(num) ? num : fallback;
}

function sideFromPosition(position) {
    if (typeof position === "string" && EDGES.includes(position))
        return position;
    return EDGES[Number(position)] || "top";
}

function normalizePx(value) {
    const num = Number(value);
    if (!Number.isFinite(num))
        return DEFAULT_PX;
    return Math.max(MIN_PX, Math.min(MAX_PX, Math.round(num)));
}

function clampThickness(configuredPx, maxThickness) {
    const requested = normalizePx(configuredPx);
    const cap = Number(maxThickness);
    if (Number.isFinite(cap) && cap > 0)
        return Math.max(MIN_PX, Math.min(requested, Math.max(MIN_PX, Math.floor(cap))));
    return requested;
}

function edgeStripRect(params) {
    const p = params || {};
    const side = sideFromPosition(p.side);
    const screenWidth = Math.max(0, Math.floor(finiteOr(p.screenWidth, 0)));
    const screenHeight = Math.max(0, Math.floor(finiteOr(p.screenHeight, 0)));
    if (screenWidth <= 0 || screenHeight <= 0)
        return { side: side, x: 0, y: 0, width: 0, height: 0 };

    const isVertical = side === "left" || side === "right";
    const alongExtent = isVertical ? screenHeight : screenWidth;
    const crossExtent = isVertical ? screenWidth : screenHeight;
    const rawCap = finiteOr(p.maxThickness, 0);
    const maxCap = rawCap > 0 ? Math.min(crossExtent, rawCap) : crossExtent;
    const thickness = clampThickness(p.triggerPx, maxCap);

    const rawStart = finiteOr(p.spanStart, 0);
    const rawSize = finiteOr(p.spanSize, alongExtent);
    const start = Math.max(0, Math.min(alongExtent, Math.round(rawStart)));
    const end = Math.max(start, Math.min(alongExtent, Math.round(rawStart + Math.max(0, rawSize))));
    const length = end - start;
    if (length <= 0)
        return { side: side, x: 0, y: 0, width: 0, height: 0 };

    switch (side) {
    case "bottom":
        return { side: side, x: start, y: Math.max(0, screenHeight - thickness), width: length, height: thickness };
    case "left":
        return { side: side, x: 0, y: start, width: thickness, height: length };
    case "right":
        return { side: side, x: Math.max(0, screenWidth - thickness), y: start, width: thickness, height: length };
    default:
        return { side: "top", x: start, y: 0, width: length, height: thickness };
    }
}

function fallbackSpan(config, alongExtent) {
    const extent = Math.max(0, Math.floor(finiteOr(alongExtent, 0)));
    if (extent <= 0)
        return { spanStart: 0, spanSize: 0 };
    if (config && config.barLengthMode === "percent") {
        const pct = Math.max(10, Math.min(100, finiteOr(config.barLengthValue, 100))) / 100;
        const size = Math.round(extent * pct);
        return { spanStart: Math.round((extent - size) / 2), spanSize: size };
    }
    if (config && "mode" in config && config.mode !== "taskbar") {
        const size = Math.min(extent, Math.max(160, Math.round(extent * 0.24)));
        return { spanStart: Math.round((extent - size) / 2), spanSize: size };
    }
    const pad = Math.max(0, Math.round(finiteOr(config?.barLengthPadding, 0)));
    return { spanStart: pad, spanSize: Math.max(0, extent - pad * 2) };
}

function pickPreviewScreen(preferredScreenName, reportedByScreen, coveredScreenNames, allScreenNames) {
    const reported = reportedByScreen || {};
    const covered = Array.isArray(coveredScreenNames) ? coveredScreenNames : [];
    const all = Array.isArray(allScreenNames) ? allScreenNames : [];

    if (preferredScreenName && (hasOwn(reported, preferredScreenName) || covered.includes(preferredScreenName)))
        return preferredScreenName;
    for (let i = 0; i < covered.length; i++) {
        if (hasOwn(reported, covered[i]))
            return covered[i];
    }
    if (covered.length > 0)
        return covered[0];
    if (preferredScreenName && all.includes(preferredScreenName))
        return preferredScreenName;
    return all[0] || (preferredScreenName && preferredScreenName !== "__proto__" ? preferredScreenName : "");
}
