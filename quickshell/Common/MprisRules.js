.pragma library

var _YOUTUBE_ROOT_RE = /^https?:\/\/(www\.)?youtube\.com\/?($|\?|#)/i;

function isYoutubeHoverPreview(player) {
    if (!player)
        return false;
    const id = String(player.identity || "").toLowerCase();
    const desktop = ("desktopEntry" in player && player.desktopEntry) ? String(player.desktopEntry).toLowerCase() : "";
    if (!id.includes("firefox") && !id.includes("zen") && !desktop.includes("firefox") && !desktop.includes("zen"))
        return false;
    const url = String(player.url !== undefined ? player.url : (player.metadata?.["xesam:url"] || ""));
    return _YOUTUBE_ROOT_RE.test(url);
}
