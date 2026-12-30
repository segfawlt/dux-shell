pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import Quickshell.Widgets
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Widgets
import qs.Modules.DBar.Widgets
import qs.Modules.OSD
import "../../../Common/IslandGoodies.js" as Goodies

Item {
    id: root

    required property var systemModel
    required property var controller
    property color foreground: Theme.surfaceText

    readonly property bool isVertical: root.controller.isVertical
    readonly property var watcher: root.systemModel.mediaPlayback
    readonly property var player: root.watcher?.player ?? MprisController.activePlayer
    readonly property string artUrl: TrackArtService.resolvedArtUrl || root.player?.trackArtUrl || ""
    readonly property string trackTitle: root.player ? (root.watcher?.displayTitle || root.player.trackTitle || I18n.tr("Unknown Title")) : ""
    readonly property string subtitleText: {
        if (!root.player)
            return "";
        const artist = root.watcher?.displayArtist || root.player.trackArtist || I18n.tr("Unknown Artist");
        const album = root.watcher?.displayAlbum || root.player.trackAlbum || "";
        return album ? `${artist} · ${album}` : artist;
    }
    readonly property real hudHeight: Goodies.compactCrossForActivity("mediaplayback", root.controller.compactFaceThickness, root.isVertical, root.controller.dotMode, undefined, root.controller.embedded)
    readonly property bool compactInline: root.hudHeight < Theme.buttonHeightS + Theme.spacingS
    readonly property string compactArtistText: root.player ? (root.watcher?.displayArtist || root.player.trackArtist || "") : ""
    readonly property string primaryTitleText: root.compactInline && root.compactArtistText !== "" ? `${root.trackTitle} · ${root.compactArtistText}` : root.trackTitle
    readonly property real artSize: root.compactInline ? Math.max(Theme.iconSizeSmall, root.hudHeight - Theme.spacingXS * 2) : Math.max(Theme.buttonHeightS, Math.min(Theme.buttonHeightM, root.hudHeight - Theme.spacingS * 2))
    readonly property real transportSideSize: root.compactInline ? Math.max(Theme.iconSizeSmall, root.hudHeight - Theme.spacingXS * 2 - Theme.spacingXXS) : Theme.buttonHeightXS
    readonly property real transportPlaySize: root.compactInline ? Math.max(Theme.iconSize, root.hudHeight - Theme.spacingXS * 2) : Theme.buttonHeightS
    readonly property bool visualizerShown: root.controller.mediaVisualizerMode === "always" || (root.controller.mediaVisualizerMode === "playing" && (root.watcher?.playing ?? false))
    readonly property bool backdropShown: root.visible && !root.isVertical && MediaOptions.albumArtBackdrop && root.artUrl !== ""
    readonly property real controlClusterWidth: prevButton.width + playButton.width + nextButton.width + controlsRow.spacing * 2 + (root.compactInline ? 0 : Theme.spacingXS * 2)
    readonly property real horizontalNaturalWidth: Theme.spacingM * 2 + root.artSize + Theme.spacingS * 2 + Math.max(Theme.buttonHeightM * 2, Math.min(Theme.buttonHeightM * 3 + Theme.spacingM, Math.max((root.visualizerShown ? vizIcon.width + Theme.spacingXS : 0) + Math.ceil(titleMetrics.width), root.compactInline ? 0 : subtitleMetrics.width))) + root.controlClusterWidth
    readonly property real contentLength: root.isVertical ? verticalContent.naturalHeight : Math.max(root.compactInline ? 256 : 296, Math.min(380, root.horizontalNaturalWidth))

    onContentLengthChanged: root.controller.setMediaPlaybackContentLength(root.contentLength)
    onTrackTitleChanged: {
        if (!Theme.reduceMotion && root.visible && !root.isVertical)
            artPop.restart();
    }
    onVisibleChanged: {
        if (!root.visible) {
            artPop.stop();
            artworkFrame.scale = 1;
        }
    }
    Component.onCompleted: root.controller.setMediaPlaybackContentLength(root.contentLength)

    StyledTextMetrics {
        id: titleMetrics
        font.pixelSize: root.compactInline ? Theme.fontSizeSmall : Theme.fontSizeMedium
        font.weight: root.compactInline ? Theme.fontWeightMedium : Theme.fontWeightBold
        text: root.primaryTitleText
    }

    StyledTextMetrics {
        id: subtitleMetrics
        font.pixelSize: Theme.fontSizeSmall
        text: root.subtitleText
    }

    NumberAnimation {
        id: artPop
        target: artworkFrame
        property: "scale"
        from: 0.88
        to: 1.0
        duration: 200
        easing.type: Easing.OutBack
        onStopped: artworkFrame.scale = 1
    }

    Item {
        LayoutMirroring.enabled: I18n.isRtl
        LayoutMirroring.childrenInherit: true
        anchors.fill: parent
        visible: !root.isVertical

        Loader {
            anchors.fill: parent
            active: root.backdropShown
            sourceComponent: ClippingRectangle {
                anchors.fill: parent
                radius: Math.min(Theme.cornerRadiusL, root.height * 0.36)
                color: "transparent"
                opacity: 0.28

                Image {
                    id: backdropImage
                    anchors.centerIn: parent
                    width: Math.max(parent.width, parent.height)
                    height: width
                    source: root.artUrl
                    sourceSize: Qt.size(64, 64)
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    retainWhileLoading: true
                    cache: true
                    visible: false
                }

                MultiEffect {
                    anchors.fill: backdropImage
                    source: backdropImage
                    blurEnabled: root.backdropShown
                    blurMax: 48
                    blur: 0.45
                    saturation: 0.1
                    brightness: -0.35
                }
            }
        }

        IslandSlotHoverArea {
            anchors.fill: parent
            controller: root.controller
            acceptedButtons: Qt.LeftButton | Qt.MiddleButton
            cursorShape: Qt.PointingHandCursor
            onClicked: event => {
                if (event.button === Qt.MiddleButton) {
                    if (root.player?.canTogglePlaying) {
                        SessionData.suppressOSDTemporarily();
                        root.player.togglePlaying();
                    }
                    return;
                }
                if ((event.modifiers & Qt.ShiftModifier) && root.controller.mediaAvailable) {
                    root.controller.requestActivity("media", true, true);
                    return;
                }
                if (!root.controller.requestExpand(true) && !root.controller.requestActivity("media", true, true))
                    root.controller.requestCollapse();
            }
        }

        Item {
            id: artworkFrame

            anchors.left: parent.left
            anchors.leftMargin: Theme.spacingS
            anchors.verticalCenter: parent.verticalCenter
            width: root.artSize
            height: root.artSize

            MediaArtwork {
                anchors.fill: parent
                artUrl: root.artUrl
                cornerRadius: Math.min(Theme.cornerRadiusS, width * 0.24)
            }

            Rectangle {
                anchors.fill: parent
                radius: Math.min(Theme.cornerRadiusS, width * 0.24)
                color: "transparent"
                border.width: Theme.dividerWidth
                border.color: Theme.outlineVariant
            }
        }

        Column {
            anchors.left: artworkFrame.right
            anchors.leftMargin: Theme.spacingS
            anchors.right: controlsCapsule.left
            anchors.rightMargin: Theme.spacingS
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.spacingXXS / 2

            Row {
                width: parent.width
                spacing: Theme.spacingXS

                AudioVisualization {
                    id: vizIcon
                    anchors.verticalCenter: parent.verticalCenter
                    visible: root.visualizerShown
                    width: Theme.iconSizeSmall
                    height: Theme.iconSizeSmall
                    maxBarHeight: Math.max(Theme.spacingXS, height - Theme.spacingXXS * 2)
                    idleIconName: "graphic_eq"
                }

                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.max(0, parent.width - (root.visualizerShown ? vizIcon.width + Theme.spacingXS : 0))
                    text: root.primaryTitleText
                    textFormat: Text.PlainText
                    color: root.foreground
                    font.pixelSize: root.compactInline ? Theme.fontSizeSmall : Theme.fontSizeMedium
                    font.weight: root.compactInline ? Theme.fontWeightMedium : Theme.fontWeightBold
                    wrapMode: Text.NoWrap
                    elide: Text.ElideRight
                }
            }

            StyledText {
                width: parent.width
                visible: !root.compactInline
                text: root.subtitleText
                textFormat: Text.PlainText
                color: Theme.withAlpha(root.foreground, Theme.surfaceTextSecondary.a)
                font.pixelSize: Theme.fontSizeSmall
                wrapMode: Text.NoWrap
                elide: Text.ElideRight
            }
        }

        Rectangle {
            id: controlsCapsule

            anchors.right: parent.right
            anchors.rightMargin: Theme.spacingS
            anchors.verticalCenter: parent.verticalCenter
            width: controlsRow.implicitWidth + (root.compactInline ? 0 : Theme.spacingXS * 2)
            height: root.compactInline ? root.transportPlaySize : playButton.height + Theme.spacingXS
            radius: height / 2
            color: root.compactInline ? "transparent" : Theme.withAlpha(Theme.chipSurface, 0.72)
            border.width: root.compactInline ? 0 : Theme.dividerWidth
            border.color: Theme.outlineVariant

            Row {
                id: controlsRow
                anchors.centerIn: parent
                spacing: Theme.spacingXXS

                MediaTransportButton {
                    id: prevButton
                    anchors.verticalCenter: parent.verticalCenter
                    mediaAction: "previous"
                    width: root.transportSideSize
                    height: root.transportSideSize
                    buttonSize: root.transportSideSize
                    iconSize: Theme.iconSizeSmall
                    round: true
                    variant: "standard"
                    iconColor: root.foreground
                    enabled: root.player?.canGoPrevious ?? false
                    playing: root.watcher?.playing ?? false
                }

                MediaTransportButton {
                    id: playButton
                    anchors.verticalCenter: parent.verticalCenter
                    mediaAction: "play"
                    width: root.transportPlaySize
                    height: root.transportPlaySize
                    buttonSize: root.transportPlaySize
                    iconSize: Theme.iconSizeSmall
                    round: false
                    variant: "filled"
                    iconColor: MediaAccentService.onAccentContainer
                    containerColor: MediaAccentService.accentContainer
                    contentColor: MediaAccentService.onAccentContainer
                    enabled: root.player?.canTogglePlaying ?? false
                    playing: root.watcher?.playing ?? false
                }

                MediaTransportButton {
                    id: nextButton
                    anchors.verticalCenter: parent.verticalCenter
                    mediaAction: "next"
                    width: root.transportSideSize
                    height: root.transportSideSize
                    buttonSize: root.transportSideSize
                    iconSize: Theme.iconSizeSmall
                    round: true
                    variant: "standard"
                    iconColor: root.foreground
                    enabled: root.player?.canGoNext ?? false
                    playing: root.watcher?.playing ?? false
                }
            }
        }
    }

    MediaPlaybackContent {
        id: verticalContent

        anchors.fill: parent
        visible: root.isVertical
        watcher: root.watcher
        foreground: root.foreground
        vertical: true
        innerHeight: root.height
        edge: Theme.spacingXS
        trailingEdge: Theme.spacingM
        controlPadding: Theme.spacingXS
        inlineText: false
        backgroundRadius: Math.min(root.width / 2, root.controller.pillRadius)
    }
}
