.pragma library
.import "./settings/DockConfig.js" as DockConfig

const finiteOr = DockConfig.configuredFiniteOr;

function configuredDockReservationDp(config, usesNotch, connectedToFrame) {
    return DockConfig.configuredReservation(config, usesNotch === true, connectedToFrame === true, true);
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
    const dockPx = Math.max(0, finiteOr(toPx(reservationDp), 0));
    if (dockPx <= 0)
        return 0;
    const rawFrameInset = connectedToFrame ? p.connectedFrameInsetPx : ((p.frameVisible === true || connectedFrameMode) ? p.floatingFrameInsetPx : 0);
    const frameInsetPx = Math.max(0, finiteOr(rawFrameInset, 0));
    const popupDistance = Math.max(0, finiteOr(p.popupDistance, 0));
    const connectedCornerPx = connectedFrameMode ? Math.max(0, finiteOr(p.connectedCornerPx, 0)) : 0;
    return frameInsetPx + dockPx + popupDistance + connectedCornerPx;
}

function toastEdgeInsetPx(params) {
    const p = params || {};
    const minMargin = Math.max(0, finiteOr(p.minMargin, 0));
    const barOffset = Math.max(0, finiteOr(p.barOffset, 0));
    const islandOffset = Math.max(0, finiteOr(p.islandOffset, 0));
    const islandGap = Math.max(0, finiteOr(p.islandGap, 0));
    const dockOffset = Math.max(0, finiteOr(p.dockOffset, 0));
    const frameOffset = Math.max(0, finiteOr(p.frameOffset, 0));
    const renderPadding = Math.max(0, finiteOr(p.renderPadding, 0));
    const shadowEnabled = p.shadowEnabled === true;

    const islandClearance = islandOffset > 0 ? islandOffset + islandGap : 0;
    const dockAndFrame = dockOffset + frameOffset;
    const dockClearance = dockAndFrame > 0 ? dockAndFrame + (shadowEnabled ? Math.max(minMargin, renderPadding) : minMargin) : 0;
    return Math.max(minMargin, barOffset, islandClearance, dockClearance);
}
