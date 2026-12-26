pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Services
import qs.Modules.Plugins
import "../../Common/IslandGoodies.js" as Goodies
import "../../DCommon/Common/WheelInput.js" as WheelInput

BasePill {
    id: root
    property var widgetData: null
    property var surfaceContext: null
    property real scrollAccumulatorY: 0
    readonly property real touchpadThreshold: 100
    enableBackgroundHover: true
    acceptMiddleClick: true
    MediaActivitySource { id: source }
    onMiddleClicked: {
        if (source.player?.canTogglePlaying) {
            SessionData.suppressOSDTemporarily();
            source.player.togglePlaying();
        }
    }
    onWheel: wheelEvent => {
        if (!wheelEvent || WheelInput.isHorizontal(wheelEvent))
            return;
        const deltaY = wheelEvent.angleDelta?.y ?? 0;
        if (deltaY === 0) {
            if (wheelEvent.phase === Qt.ScrollEnd)
                root.scrollAccumulatorY = 0;
            return;
        }
        const isTouchpad = WheelInput.isTouchpad(wheelEvent);
        if (isTouchpad && wheelEvent.phase === Qt.ScrollBegin)
            root.scrollAccumulatorY = 0;
        const scrollMode = SettingsData.widgetOption("music", root.widgetData, "audioScrollMode");
        const res = Goodies.mediaWheelAction(scrollMode, deltaY, isTouchpad, root.scrollAccumulatorY, root.touchpadThreshold, SettingsData.audioWheelScrollAmount, {
            available: !!source.player,
            volumeSupported: source.player?.volumeSupported ?? false,
            volume: source.player?.volume ?? 0,
            canSeek: source.player?.canSeek ?? false,
            position: source.player?.position ?? 0,
            length: source.player?.length ?? 0
        });
        root.scrollAccumulatorY = res.remainder;
        wheelEvent.accepted = res.accepted;
        if (!res.accepted)
            return;
        switch (res.action) {
        case "volume":
            if (source.player) {
                SessionData.suppressOSDTemporarily();
                source.player.volume = res.value;
            }
            break;
        case "previous":
            SessionData.suppressOSDTemporarily();
            MprisController.previousOrRewind();
            break;
        case "next":
            SessionData.suppressOSDTemporarily();
            MprisController.next();
            break;
        case "seek":
            if (source.player) {
                SessionData.suppressOSDTemporarily();
                source.player.position = res.value;
            }
            break;
        }
    }
    content: Component {
        MediaActivityFace {
            mediaModel: source
            widgetData: root.widgetData
            dense: true
            isVertical: root.isVerticalOrientation
            contentScale: root.surfaceContext?.kind === "dock" ? root.widgetThickness / 40 : 1
            artworkSize: Math.min(root.widgetThickness, Theme.iconSizeLarge * contentScale)
            artworkVisible: SettingsData.widgetOption("music", root.widgetData, "mediaShowCoverArt")
            lyricsEnabled: SettingsData.widgetOption("music", root.widgetData, "mediaShowLyrics")
            scrollLyrics: SettingsData.widgetOption("music", root.widgetData, "mediaScrollLyrics")
            enabled: root.surfaceLive
            onClockClicked: root.clicked()
        }
    }
}
