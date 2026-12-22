.pragma library

function finiteOr(value, fallback) {
    if (value === null || value === undefined || value === "" || typeof value === "boolean")
        return fallback;
    const num = Number(value);
    return Number.isFinite(num) ? num : fallback;
}

function nonNeg(value) {
    const num = finiteOr(value, 0);
    return num > 0 ? num : 0;
}

function zeroRect() {
    return { x: 0, y: 0, width: 0, height: 0 };
}

function rangesOverlap(aStart, aSize, bStart, bSize) {
    const a0 = Number(aStart);
    const aw = Number(aSize);
    const b0 = Number(bStart);
    const bw = Number(bSize);
    if (!Number.isFinite(a0) || !Number.isFinite(aw) || !Number.isFinite(b0) || !Number.isFinite(bw))
        return false;
    return aw > 0 && bw > 0 && a0 < b0 + bw && b0 < a0 + aw;
}

function overlapLength(aStart, aSize, bStart, bSize) {
    const end = Math.min(aStart + aSize, bStart + bSize);
    const start = Math.max(aStart, bStart);
    return end > start ? end - start : 0;
}

function rectOverlapArea(a, b) {
    if (!a || !b || a.width <= 0 || a.height <= 0 || b.width <= 0 || b.height <= 0)
        return 0;
    return overlapLength(a.x, a.width, b.x, b.width) * overlapLength(a.y, a.height, b.y, b.height);
}

function totalOverlapArea(rect, list) {
    if (!rect || !Array.isArray(list) || list.length === 0)
        return 0;
    let total = 0;
    for (let i = 0; i < list.length; i++)
        total += rectOverlapArea(rect, list[i]);
    return total;
}

function normalizeObstacle(raw) {
    if (!raw)
        return null;
    const x = finiteOr(raw.x, NaN);
    const y = finiteOr(raw.y, NaN);
    const width = finiteOr(raw.width, 0);
    const height = finiteOr(raw.height, 0);
    if (!Number.isFinite(x) || !Number.isFinite(y) || width <= 0 || height <= 0)
        return null;
    return {
        x: x,
        y: y,
        width: width,
        height: height,
        seamEligible: raw.seamEligible === true
    };
}

function popoutObstacleRect(metrics) {
    if (!metrics)
        return zeroRect();
    const rawW = metrics.width !== undefined ? metrics.width : metrics.alignedWidth;
    const rawH = metrics.height !== undefined ? metrics.height : metrics.alignedHeight;
    const width = finiteOr(rawW, 0);
    const height = finiteOr(rawH, 0);
    if (width <= 0 || height <= 0)
        return zeroRect();
    const rawX = metrics.x !== undefined ? metrics.x : metrics.alignedX;
    const rawY = metrics.y !== undefined ? metrics.y : metrics.alignedY;
    const x = finiteOr(rawX, NaN);
    const y = finiteOr(rawY, NaN);
    if (!Number.isFinite(x) || !Number.isFinite(y))
        return zeroRect();
    const left = nonNeg(metrics.leftOverflow);
    const right = nonNeg(metrics.rightOverflow);
    const top = nonNeg(metrics.topOverflow) + nonNeg(metrics.sideTopOverflow);
    const bottom = nonNeg(metrics.bottomOverflow) + nonNeg(metrics.sideBottomOverflow);
    return {
        x: x - left,
        y: y - top,
        width: width + left + right,
        height: height + top + bottom
    };
}

function toastAvoidedYPx(params) {
    const p = params || {};
    const baseY = nonNeg(p.baseY);
    const toastX = finiteOr(p.toastX, NaN);
    const toastWidth = nonNeg(p.toastWidth);
    const toastHeight = nonNeg(p.toastHeight);
    const gap = nonNeg(p.gap);
    const rawOsds = Array.isArray(p.osdRects) ? p.osdRects : [p.osdRect];
    const osds = [];
    for (let i = 0; i < rawOsds.length; i++) {
        const osd = normalizeObstacle(rawOsds[i]);
        if (osd)
            osds.push(osd);
    }
    if (osds.length === 0 || !Number.isFinite(toastX) || toastWidth <= 0 || toastHeight <= 0)
        return baseY;
    let curY = baseY;
    for (let pass = 0; pass < osds.length; pass++) {
        let changed = false;
        for (let i = 0; i < osds.length; i++) {
            const osd = osds[i];
            if (rangesOverlap(toastX, toastWidth, osd.x, osd.width) && rangesOverlap(curY, toastHeight, osd.y, osd.height)) {
                const nextY = Math.max(curY, osd.y + osd.height + gap);
                if (nextY > curY) {
                    curY = nextY;
                    changed = true;
                }
            }
        }
        if (!changed)
            break;
    }
    if (curY === baseY)
        return baseY;
    const screenHeight = nonNeg(p.screenHeight);
    const bottomInset = nonNeg(p.bottomInset);
    if (screenHeight > 0 && curY + toastHeight > screenHeight - bottomInset) {
        const clampedY = Math.max(baseY, screenHeight - bottomInset - toastHeight);
        const clampedRect = { x: toastX, y: clampedY, width: toastWidth, height: toastHeight };
        const baseRect = { x: toastX, y: baseY, width: toastWidth, height: toastHeight };
        return totalOverlapArea(clampedRect, osds) < totalOverlapArea(baseRect, osds) ? clampedY : baseY;
    }
    return curY;
}

function canSeamTo(obs, x, width, anchorsTop, restEdge, connectedMode, notifBarSide, stackLeft, frameCloseGaps, cornerPx, surfaceRadius) {
    if (!connectedMode || !obs.seamEligible)
        return false;
    const margin = cornerPx + surfaceRadius;
    const clearsLeft = obs.x + margin <= x;
    const clearsRight = x + width + margin <= obs.x + obs.width;
    if (notifBarSide === "top" || notifBarSide === "bottom") {
        const touchesAnchor = anchorsTop ? obs.y <= restEdge + 1 : obs.y + obs.height >= restEdge - 1;
        return touchesAnchor && clearsLeft && clearsRight;
    }
    if (!frameCloseGaps)
        return false;
    return stackLeft
        ? obs.x <= x + 1 && clearsRight
        : clearsLeft && x + width <= obs.x + obs.width + 1;
}

function resolveStackAvoidance(params) {
    const none = { offset: 0, seam: false, edge: 0, dx: 0 };
    const p = params || {};
    const width = nonNeg(p.width);
    const height = nonNeg(p.height);
    const screenWidth = nonNeg(p.screenWidth);
    const screenHeight = nonNeg(p.screenHeight);
    if (width <= 0 || height <= 0 || screenWidth <= 0 || screenHeight <= 0)
        return none;

    const rawList = Array.isArray(p.obstacles) ? p.obstacles : [];
    const valid = [];
    for (let i = 0; i < rawList.length; i++) {
        const obs = normalizeObstacle(rawList[i]);
        if (obs)
            valid.push(obs);
    }
    if (valid.length === 0)
        return none;

    const anchorsTop = p.anchorsTop === true;
    const stackLeft = p.stackLeft === true;
    const stackCentered = p.stackCentered === true;
    const notifBarSide = typeof p.notifBarSide === "string" ? p.notifBarSide : "top";
    const x = finiteOr(p.x, NaN);
    if (!Number.isFinite(x))
        return none;
    const edgeBase = nonNeg(p.edgeBase);
    const topMargin = nonNeg(p.topMargin);
    const leftMargin = nonNeg(p.leftMargin);
    const rightMargin = nonNeg(p.rightMargin);
    const farEdgeInset = nonNeg(p.farEdgeInset);
    const popupDistance = nonNeg(p.popupDistance);
    const connectedMode = p.connectedMode === true;
    const cornerPx = connectedMode ? nonNeg(p.connectedCornerPx) : 0;
    const surfaceRadius = connectedMode ? nonNeg(p.connectedSurfaceRadius) : 0;
    const frameCloseGaps = p.frameCloseGaps === true;
    const heldBeside = p.heldBeside === true;
    const apart = popupDistance + cornerPx;

    const restTop = edgeBase + topMargin;
    const restBottom = screenHeight - edgeBase - topMargin;
    const restY = anchorsTop ? restTop : restBottom - height;
    const restEdge = anchorsTop ? restTop : restBottom;

    const ordered = valid
        .filter(obs => rangesOverlap(x, width, obs.x, obs.width))
        .slice()
        .sort((a, b) => anchorsTop ? (a.y - b.y) || (a.x - b.x) : ((b.y + b.height) - (a.y + a.height)) || (a.x - b.x));

    let curTop = restTop;
    let curBottom = restBottom;
    let hitCount = 0;
    let seam = false;
    let edge = 0;
    const maxPasses = ordered.length;

    for (let pass = 0; pass < maxPasses; pass++) {
        let advanced = false;
        for (let i = 0; i < ordered.length; i++) {
            const obs = ordered[i];
            const curY = anchorsTop ? curTop : curBottom - height;
            if (!rangesOverlap(curY, height, obs.y, obs.height))
                continue;
            const isFirst = hitCount === 0;
            const useSeam = isFirst && canSeamTo(obs, x, width, anchorsTop, restEdge, connectedMode, notifBarSide, stackLeft, frameCloseGaps, cornerPx, surfaceRadius);
            const gap = useSeam ? 0 : apart;
            const target = anchorsTop ? Math.round(obs.y + obs.height + gap) : Math.round(obs.y - gap);
            const moves = anchorsTop ? target > curTop : target < curBottom;
            hitCount++;
            if (isFirst && useSeam) {
                seam = true;
                edge = target;
            } else if (moves) {
                seam = false;
                edge = 0;
            }
            if (moves) {
                if (anchorsTop)
                    curTop = target;
                else
                    curBottom = target;
                advanced = true;
            }
        }
        if (!advanced)
            break;
    }

    if (hitCount === 0)
        return none;

    const offset = Math.max(0, anchorsTop ? curTop - restTop : restBottom - curBottom);
    const fitsVertically = anchorsTop
        ? curTop + height <= screenHeight - farEdgeInset
        : curBottom - height >= farEdgeInset;
    const vertical = { offset: offset, seam: seam, edge: edge, dx: 0 };

    if (fitsVertically && !heldBeside)
        return vertical;

    const vObs = valid.filter(obs => rangesOverlap(restY - apart, height + apart * 2, obs.y, obs.height));
    const candidateDx = [];
    for (let i = 0; i < vObs.length; i++) {
        const obs = vObs[i];
        const leftDx = obs.x - apart - (x + width);
        const rightDx = obs.x + obs.width + apart - x;
        if (stackCentered) {
            if (leftDx !== 0)
                candidateDx.push(leftDx);
            if (rightDx !== 0)
                candidateDx.push(rightDx);
        } else if (stackLeft) {
            if (rightDx > 0)
                candidateDx.push(rightDx);
        } else if (leftDx < 0) {
            candidateDx.push(leftDx);
        }
    }

    candidateDx.sort((a, b) => (Math.abs(a) - Math.abs(b)) || (a - b));

    for (let i = 0; i < candidateDx.length; i++) {
        const dx = candidateDx[i];
        const candX = x + dx;
        if (candX < leftMargin || candX + width > screenWidth - rightMargin)
            continue;
        let clear = true;
        for (let j = 0; j < vObs.length; j++) {
            const obs = vObs[j];
            if (rangesOverlap(candX, width, obs.x - apart, obs.width + apart * 2)) {
                clear = false;
                break;
            }
        }
        if (clear)
            return { offset: 0, seam: false, edge: 0, dx: dx };
    }

    if (fitsVertically)
        return vertical;

    const maxOffset = Math.max(0, screenHeight - edgeBase - topMargin - farEdgeInset - height);
    const clampedOffset = Math.min(offset, maxOffset);
    if (clampedOffset > 0) {
        const clampedRect = {
            x: x,
            y: anchorsTop ? restTop + clampedOffset : restBottom - clampedOffset - height,
            width: width,
            height: height
        };
        const restRect = { x: x, y: restY, width: width, height: height };
        if (totalOverlapArea(clampedRect, valid) < totalOverlapArea(restRect, valid))
            return { offset: clampedOffset, seam: false, edge: 0, dx: 0 };
    }

    return none;
}
