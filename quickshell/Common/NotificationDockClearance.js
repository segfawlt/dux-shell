.pragma library
.import "./settings/DockConfig.js" as DockConfig

function finiteOr(value, fallback) {
    const num = Number(value);
    return Number.isFinite(num) ? num : fallback;
}

function configuredDockReservationDp(config, usesNotch, connectedToFrame) {
    if (!config || !config.enabled)
        return 0;
    const thickness = Math.max(0, finiteOr(DockConfig.effectiveThickness(config), 0));
    if (thickness <= 0)
        return 0;
    if (config.mode === "taskbar" || connectedToFrame)
        return thickness;
    const margin = usesNotch ? 0 : Math.max(0, finiteOr(config.margin, 0));
    const border = (!usesNotch && config.borderEnabled === true) ? Math.max(0, finiteOr(config.borderThickness, 0)) * 2 : 0;
    const gap = finiteOr(config.bottomGap, 0);
    return Math.max(0, thickness + margin + border + gap);
}

function dockEdgeMarginPx(params) {
    const p = params || {};
    const config = p.config;
    const connectedFrameMode = p.connectedFrameMode === true;
    const connectedToFrame = connectedFrameMode && !(config && config.useOverlayLayer === true);
    const reservationDp = configuredDockReservationDp(config, p.usesNotch === true, connectedToFrame);
    if (reservationDp <= 0)
        return 0;
    const toPx = typeof p.px === "function" ? p.px : (v => Math.round(v));
    const dockPx = Math.max(0, Math.round(finiteOr(toPx(reservationDp), 0)));
    if (dockPx <= 0)
        return 0;
    const rawFrameInset = connectedToFrame ? p.connectedFrameInsetPx : ((p.frameVisible === true || connectedFrameMode) ? p.floatingFrameInsetPx : 0);
    const frameInsetPx = Math.max(0, Math.round(finiteOr(rawFrameInset, 0)));
    const popupDistance = Math.max(0, finiteOr(p.popupDistance, 0));
    const connectedCornerPx = connectedFrameMode ? Math.max(0, finiteOr(p.connectedCornerPx, 0)) : 0;
    return frameInsetPx + dockPx + popupDistance + connectedCornerPx;
}
