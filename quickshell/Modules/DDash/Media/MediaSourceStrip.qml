pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Services.Mpris
import qs.Common
import qs.Services
import qs.DCommon.Common as DCommon
import qs.DCommon.Widgets
import qs.Widgets
import qs.Modules.DDash
import qs.Modules.DBar.Widgets
import "MediaSources.js" as MediaSources
import "../../../DCommon/Common/WheelInput.js" as WheelInput

Item {
    id: root

    required property var player
    property bool showListeningPrefix: true

    LayoutMirroring.enabled: I18n.isRtl
    LayoutMirroring.childrenInherit: true

    readonly property var sources: root.player.mediaSources ?? []
    readonly property bool multiSource: sources.length >= 2
    readonly property int otherCount: Math.max(0, sources.length - 1)
    readonly property bool otherSourcesLive: (root.player.otherLiveCount ?? 0) > 0
    readonly property int activeIndex: MediaSources.activeSourceIndex(sources, root.player.activeSourceKey ?? "")
    readonly property var activeEntry: (activeIndex >= 0 && activeIndex < sources.length) ? (sources[activeIndex] ?? null) : null
    readonly property bool isMpris: activeEntry ? (activeEntry.kind === "mpris" && !!activeEntry.player) : !root.player.streamFocused
    readonly property bool isPlaying: activeEntry ? (isMpris && activeEntry.player.playbackState === MprisPlaybackState.Playing) : (isMpris && !!root.player.presentation?.playing)
    readonly property bool isMuted: !isMpris && (activeEntry ? (!activeEntry.stream || AudioService.isSilent(activeEntry.stream)) : root.player.volumeMuted)
    readonly property string labelText: activeEntry?.chipLabel ?? root.player.presentation?.identity ?? ""
    readonly property string sourceKey: activeEntry?.key ?? ""
    readonly property bool hasSource: activeEntry !== null || labelText !== ""
    readonly property bool playerLive: !!root.player.live
    readonly property bool animationsActive: root.playerLive && !Theme.reduceMotion
    readonly property real liveDotSize: Theme.spacingXS + Theme.spacingXXS
    property bool tooltipSuppressed: false

    readonly property Item primaryButton: hasSource ? selectorPill : null
    readonly property var panelButtons: primaryButton ? [primaryButton] : []
    readonly property var focusTargets: primaryButton ? [primaryButton] : []

    implicitHeight: showListeningPrefix
        ? listeningCaption.implicitHeight + Theme.spacingS + Theme.buttonHeightXS
        : Theme.buttonHeightXS

    onPlayerLiveChanged: {
        if (!playerLive)
            clearHoverState();
    }

    onHasSourceChanged: {
        if (!hasSource)
            clearHoverState();
    }

    onSourceKeyChanged: tooltipSuppressed = false

    function centerStatusIcon() {
        if (isMpris)
            return isPlaying ? "graphic_eq" : "play_arrow";
        return isMuted ? "volume_off" : "volume_up";
    }

    function sourceStatusText() {
        const playersLabel = I18n.tr("Players", "Media player selection");
        if (!activeEntry)
            return labelText !== "" ? [labelText, playersLabel].join(" · ") : playersLabel;
        const stateLabel = isMpris
            ? (isPlaying ? I18n.tr("Playing", "Audio output currently playing media") : I18n.tr("Paused"))
            : (isMuted ? I18n.tr("Muted") : I18n.tr("Active", "Unmuted audio stream status"));
        const base = activeEntry.tooltip || activeEntry.chipLabel || "";
        const extra = otherCount > 0 ? ("+" + otherCount) : "";
        return [base, stateLabel, extra, playersLabel].filter(Boolean).join(" · ");
    }

    function dismissStripTooltip() {
        tooltipDwellTimer.stop();
        stripTooltip.dismiss();
        stripTooltip.target = null;
    }

    function clearHoverState() {
        root.tooltipSuppressed = false;
        dismissStripTooltip();
    }

    function presentPillTooltip() {
        if (!root.hasSource || !root.playerLive || root.tooltipSuppressed || !selectorPill.visible || !selectorPill.enabled)
            return;
        const tip = selectorPill.hoverTooltipText;
        if (tip === "")
            return;
        stripTooltip.target = selectorPill;
        stripTooltip.text = tip;
        stripTooltip.present(0);
    }

    function suppressPillTooltip() {
        root.tooltipSuppressed = true;
        dismissStripTooltip();
    }

    Timer {
        id: tooltipDwellTimer

        interval: Theme.tooltipDelay
        repeat: false
        onTriggered: root.presentPillTooltip()
    }

    DTooltipHost {
        id: stripTooltip
        side: "top"
        enabled: root.hasSource && root.playerLive
    }

    WheelHandler {
        property real wheelRemainder: 0

        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        enabled: root.multiSource && MprisController.pinnedIdentity === ""
        onEnabledChanged: wheelRemainder = 0
        onWheel: event => {
            const touchpad = WheelInput.isTouchpad(event);
            const point = touchpad ? event.pixelDelta : event.angleDelta;
            const raw = WheelInput.dominantDelta(point);
            if (raw === 0)
                return;
            const horizontalAxis = Math.abs(point.x) > Math.abs(point.y);
            const delta = -raw * (horizontalAxis && I18n.isRtl ? -1 : 1);
            if (wheelRemainder !== 0 && Math.sign(delta) !== Math.sign(wheelRemainder))
                wheelRemainder = 0;
            const threshold = touchpad ? Theme.buttonHeightM : DashMetrics.wheelNotch;
            wheelRemainder += delta;
            event.accepted = true;
            if (Math.abs(wheelRemainder) < threshold)
                return;
            const dir = wheelRemainder > 0 ? 1 : -1;
            wheelRemainder = 0;
            const next = MediaSources.stepLinearIndex(root.sources.length, root.activeIndex, dir);
            if (next >= 0 && next !== root.activeIndex) {
                root.dismissStripTooltip();
                root.player.activateSource(root.sources[next]);
            }
        }
    }

    StyledText {
        id: listeningCaption
        anchors.top: parent.top
        anchors.horizontalCenter: parent.horizontalCenter
        visible: root.showListeningPrefix && root.hasSource
        text: I18n.tr("Listening from", "Label before the active media player")
        color: Theme.onSurfaceVariant
        font.pixelSize: Theme.fontSizeMedium
        font.weight: Theme.fontWeightMedium
        wrapMode: Text.NoWrap
        elide: Text.ElideRight
    }

    StyledText {
        id: labelMeasure
        visible: false
        text: root.labelText
        font.pixelSize: Theme.fontSizeSmall
        font.weight: Theme.fontWeightMedium
        wrapMode: Text.NoWrap
    }

    StyledText {
        id: countMeasure
        visible: false
        text: "+" + root.otherCount
        font.pixelSize: Theme.fontSizeSmall
        font.weight: Theme.fontWeightMedium
        wrapMode: Text.NoWrap
    }

    DButtonGroupSegment {
        id: selectorPill

        readonly property string panelId: "players"
        readonly property bool sheetOpen: root.player.panel === panelId
        readonly property string hoverTooltipText: root.sourceStatusText()
        readonly property real padH: Theme.spacingM
        readonly property real vizSize: Theme.iconSizeSmall - Theme.spacingXXS
        readonly property real availableWidth: Math.max(0, root.width)
        readonly property real coreIconChevronWidth: padH * 2 + Theme.iconSizeSmall + Theme.spacingXS + Theme.iconSizeSmall
        readonly property bool showViz: availableWidth >= coreIconChevronWidth + Theme.spacingXS + vizSize
        readonly property real badgeHeight: Theme.iconSizeSmall + Theme.spacingXXS
        readonly property real badgePadH: Theme.spacingXS + Theme.spacingXXS
        readonly property real rawBadgeWidth: Math.max(badgeHeight, Math.ceil(countMeasure.implicitWidth) + badgePadH * 2)
        readonly property bool showCountBadge: root.otherCount > 0
            && availableWidth >= coreIconChevronWidth + (showViz ? Theme.spacingXS + vizSize : 0) + Theme.spacingXS + rawBadgeWidth
        readonly property real badgeWidth: showCountBadge ? rawBadgeWidth : 0
        readonly property real nonLabelWidth: coreIconChevronWidth
            + (showViz ? Theme.spacingXS + vizSize : 0)
            + (showCountBadge ? Theme.spacingXS + badgeWidth : 0)
        readonly property real rawLabelWidth: Math.ceil(labelMeasure.implicitWidth)
        readonly property real maxLabelWidth: rawLabelWidth > 0
            ? Math.max(0, availableWidth - nonLabelWidth - Theme.spacingXS)
            : 0
        readonly property real revealedLabelWidth: Math.min(rawLabelWidth, maxLabelWidth)
        readonly property real labelBlockWidth: revealedLabelWidth > 0 ? Theme.spacingXS + revealedLabelWidth : 0

        anchors.bottom: root.showListeningPrefix ? parent.bottom : undefined
        anchors.horizontalCenter: root.showListeningPrefix ? parent.horizontalCenter : undefined
        anchors.left: root.showListeningPrefix ? undefined : parent.left
        anchors.verticalCenter: root.showListeningPrefix ? undefined : parent.verticalCenter

        checkable: false
        checked: true
        first: true
        last: true
        visible: root.hasSource
        enabled: root.hasSource
        height: Theme.buttonHeightXS
        width: Math.min(availableWidth, nonLabelWidth + labelBlockWidth)
        animateShape: root.animationsActive
        animateColor: root.animationsActive
        selectedColor: root.player.accentContainer
        selectedContentColor: root.player.onAccentContainer
        unselectedColor: root.player.accentSecondaryContainer
        unselectedContentColor: root.player.onAccentSecondaryContainer
        focusRingColor: root.player.focusRing
        tooltipText: ""
        Accessible.role: Accessible.Button
        Accessible.name: hoverTooltipText

        onHoveredChanged: {
            if (hovered) {
                if (!root.playerLive || hoverTooltipText === "" || root.tooltipSuppressed) {
                    tooltipDwellTimer.stop();
                    return;
                }
                tooltipDwellTimer.restart();
                return;
            }
            root.tooltipSuppressed = false;
            root.dismissStripTooltip();
        }
        onVisualFocusChanged: {
            if (visualFocus) {
                root.tooltipSuppressed = false;
                tooltipDwellTimer.stop();
                root.presentPillTooltip();
                return;
            }
            if (!hovered)
                root.dismissStripTooltip();
        }
        onHoverTooltipTextChanged: {
            if (stripTooltip.shown) {
                if (hoverTooltipText === "" || root.tooltipSuppressed)
                    root.dismissStripTooltip();
                else
                    stripTooltip.text = hoverTooltipText;
            }
        }
        onPressedChanged: {
            if (pressed)
                root.suppressPillTooltip();
        }
        onClicked: {
            root.suppressPillTooltip();
            root.player.togglePanel(panelId, selectorPill);
        }
        Component.onDestruction: root.clearHoverState()

        Item {
            anchors.centerIn: parent
            width: Math.max(0, selectorPill.width - selectorPill.padH * 2)
            height: parent.height
            clip: true

            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.spacingXS

                AppIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    appId: root.activeEntry?.appId ?? ""
                    iconSize: Theme.iconSizeSmall
                    fallbackIconName: root.isMpris ? "music_note" : "volume_up"
                    fallbackIconColor: selectorPill.contentColor

                    Behavior on fallbackIconColor {
                        enabled: root.animationsActive
                        DCommon.DColorAnim {
                            duration: Theme.expressiveDurations.expressiveEffects
                            easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
                        }
                    }
                }

                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: selectorPill.revealedLabelWidth > 0
                    width: selectorPill.revealedLabelWidth
                    text: root.labelText
                    font.pixelSize: Theme.fontSizeSmall
                    font.weight: Theme.fontWeightMedium
                    wrapMode: Text.NoWrap
                    elide: Text.ElideRight
                    color: selectorPill.contentColor

                    Behavior on color {
                        enabled: root.animationsActive
                        DCommon.DColorAnim {
                            duration: Theme.expressiveDurations.expressiveEffects
                            easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
                        }
                    }
                }

                AudioVisualization {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: selectorPill.showViz
                    width: selectorPill.vizSize
                    height: selectorPill.vizSize
                    maxBarHeight: Math.max(minBarHeight, height - Theme.spacingXXS)
                    isPlaying: selectorPill.showViz && root.isPlaying && root.playerLive && !Theme.reduceMotion
                    idleIconName: root.centerStatusIcon()
                    barColor: selectorPill.contentColor

                    Behavior on barColor {
                        enabled: root.animationsActive
                        DCommon.DColorAnim {
                            duration: Theme.expressiveDurations.expressiveEffects
                            easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
                        }
                    }
                }

                Item {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: selectorPill.showCountBadge
                    width: selectorPill.badgeWidth
                    height: selectorPill.badgeHeight

                    Rectangle {
                        id: countBadge

                        anchors.fill: parent
                        radius: height / 2
                        color: Theme.withAlpha(selectorPill.contentColor, Theme.tonalTintAlpha)

                        StyledText {
                            anchors.centerIn: parent
                            text: "+" + root.otherCount
                            font.pixelSize: Theme.fontSizeSmall
                            font.weight: Theme.fontWeightMedium
                            wrapMode: Text.NoWrap
                            color: selectorPill.contentColor
                        }
                    }

                    Rectangle {
                        visible: root.otherSourcesLive
                        width: root.liveDotSize
                        height: root.liveDotSize
                        radius: width / 2
                        anchors.right: countBadge.right
                        anchors.rightMargin: -Theme.spacingXXS
                        anchors.top: countBadge.top
                        anchors.topMargin: -Theme.spacingXXS
                        color: root.player.accent
                        border.width: Theme.outlineWidth
                        border.color: selectorPill.color
                    }
                }

                DIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: selectorPill.sheetOpen ? "expand_less" : "expand_more"
                    size: Theme.iconSizeSmall
                    color: selectorPill.contentColor

                    Behavior on color {
                        enabled: root.animationsActive
                        DCommon.DColorAnim {
                            duration: Theme.expressiveDurations.expressiveEffects
                            easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
                        }
                    }
                }
            }
        }

        MouseArea {
            anchors.fill: parent
            enabled: !!root.activeEntry && (root.isMpris ? !!root.activeEntry.player : !!root.activeEntry.stream?.audio)
            acceptedButtons: Qt.MiddleButton | Qt.RightButton
            cursorShape: Qt.PointingHandCursor
            onPressed: root.suppressPillTooltip()
            onClicked: {
                root.suppressPillTooltip();
                root.player.toggleSourcePlayback(root.activeEntry);
            }
        }
    }
}
