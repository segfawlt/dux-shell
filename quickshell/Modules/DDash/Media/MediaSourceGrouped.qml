pragma ComponentBehavior: Bound

import QtQuick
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
    readonly property bool otherSourcesLive: {
        for (let i = 0; i < sources.length; i++) {
            if (i === activeIndex)
                continue;
            if (root.player.isSourceLive(sources[i]))
                return true;
        }
        return false;
    }
    readonly property int activeIndex: MediaSources.activeSourceIndex(sources, root.player.activeSourceKey ?? "")
    readonly property var activeEntry: (activeIndex >= 0 && activeIndex < sources.length) ? (sources[activeIndex] ?? null) : null
    readonly property bool isMpris: activeEntry ? (activeEntry.kind === "mpris" && !!activeEntry.player) : !root.player.streamFocused
    readonly property var activeStatus: root.player.entryStatus(activeEntry)
    readonly property string labelText: activeEntry?.chipLabel ?? root.player.presentation?.identity ?? ""
    readonly property string sourceKey: activeEntry?.key ?? ""
    readonly property bool hasSource: activeEntry !== null || labelText !== ""
    readonly property bool playerLive: !!root.player.live
    readonly property bool sheetOpen: root.player.panel === "players"
    readonly property bool animationsActive: root.playerLive && !Theme.reduceMotion && DashMetrics.animationsEnabled
    readonly property real liveDotSize: Theme.spacingXS + Theme.spacingXXS
    property bool tooltipSuppressed: false

    readonly property real rawPrefixWidth: Math.ceil(prefixMeasure.implicitWidth)
    readonly property real prefixCap: Math.floor(Math.max(0, root.width) * DashMetrics.mediaDeviceNameWidthRatio)
    readonly property real seamGap: Theme.pillControls ? Theme.groupedListGap : Theme.spacingXXS
    readonly property real leadPadStart: Theme.spacingM
    readonly property real leadPadEnd: Theme.spacingS + Theme.spacingXXS
    readonly property real trailPadH: otherCount > 0 ? (Theme.spacingS + Theme.spacingXXS) : Theme.spacingS
    readonly property real vizSize: Theme.iconSizeSmall - Theme.spacingXXS
    readonly property real peekAvatarSize: Theme.iconSizeSmall + Theme.spacingXXS
    readonly property real peekIconSize: Theme.iconSizeSmall - Theme.spacingXXS
    readonly property real peekOverlap: Theme.spacingXS
    readonly property real badgeHeight: Theme.iconSizeSmall + Theme.spacingXXS
    readonly property real badgePadH: Theme.spacingXS + Theme.spacingXXS
    readonly property real oneDigitBadgeWidth: badgeWidthFor(oneDigitCountMeasure)
    readonly property real multiDigitBadgeWidth: badgeWidthFor(multiDigitCountMeasure)

    readonly property real leadCoreNoViz: leadPadStart + Theme.iconSizeSmall + leadPadEnd
    readonly property bool wantsTrailingStatus: MediaSources.shouldShowTrailingStatus(activeStatus, leadAppIcon.showingFallback)
    readonly property real minLeadComfort: leadCoreNoViz + Theme.spacingXS + Theme.buttonHeightXS + (wantsTrailingStatus ? Theme.spacingXS + vizSize : 0)
    readonly property real collapsedTrailFloor: otherCount > 0
        ? (trailPadH * 2 + (otherCount < 10 ? oneDigitBadgeWidth : multiDigitBadgeWidth) + Theme.spacingXS + Theme.iconSizeSmall)
        : 0
    readonly property bool canFitPrefix: showListeningPrefix && hasSource && rawPrefixWidth > 0
        && root.width >= (rawPrefixWidth + Theme.spacingM + minLeadComfort + (otherCount > 0 ? seamGap + collapsedTrailFloor : 0))
    readonly property real prefixWidth: canFitPrefix ? Math.min(rawPrefixWidth, prefixCap) : 0
    readonly property real prefixBlockWidth: prefixWidth > 0 ? prefixWidth + Theme.spacingM : 0
    readonly property real maxSplitWidth: Math.max(0, root.width - prefixBlockWidth)

    readonly property real rawLabelWidth: Math.ceil(labelMeasure.implicitWidth)
    readonly property real fullSplitLeadWidth: leadCoreNoViz + (wantsTrailingStatus ? Theme.spacingXS + vizSize : 0) + (rawLabelWidth > 0 ? Theme.spacingXS + rawLabelWidth : 0)
    readonly property real extraIconLeadFloor: Math.min(fullSplitLeadWidth, minLeadComfort + Theme.buttonHeightXS * 2)
    readonly property int hardMaxPeekIcons: 4
    readonly property int badgeMaxPeekIcons: showListeningPrefix ? 3 : 4
    readonly property var splitHeader: MediaSources.layoutSplitSourceHeader(otherCount, maxSplitWidth, {
            seamGap: seamGap,
            trailPadH: trailPadH,
            iconSpacing: Theme.spacingXS,
            chevronSize: Theme.iconSizeSmall,
            avatarSize: peekAvatarSize,
            avatarOverlap: peekOverlap,
            minLeadWidth: minLeadComfort,
            extraIconLeadWidth: extraIconLeadFloor,
            oneDigitBadgeWidth: oneDigitBadgeWidth,
            multiDigitBadgeWidth: multiDigitBadgeWidth,
            hardMaxIcons: hardMaxPeekIcons,
            badgeMaxIcons: badgeMaxPeekIcons
        })
    readonly property bool showTrailing: !!splitHeader.showTrailing && maxSplitWidth > (leadCoreNoViz + seamGap)
    readonly property var activePeek: MediaSources.peekOtherSources(sources, activeIndex, splitHeader.peekCount, root.player.isSourceLive)
    readonly property real activeBadgeWidth: activePeek.extraCount <= 0 ? 0 : (activePeek.extraCount < 10 ? oneDigitBadgeWidth : multiDigitBadgeWidth)
    readonly property real targetTrailingWidth: showTrailing ? Math.min(Math.max(0, maxSplitWidth - leadCoreNoViz - seamGap), splitHeader.trailingWidth) : 0
    readonly property real availLeadWidth: Math.max(0, maxSplitWidth - (targetTrailingWidth > 0 ? seamGap + targetTrailingWidth : 0))
    readonly property bool showInlineChevron: !showTrailing && availLeadWidth >= (leadCoreNoViz + Theme.spacingXS + Theme.iconSizeSmall)
    readonly property real leadCoreWithChevron: leadCoreNoViz + (showInlineChevron ? Theme.spacingXS + Theme.iconSizeSmall : 0)
    readonly property bool showViz: wantsTrailingStatus && availLeadWidth >= (leadCoreWithChevron + Theme.spacingXS + vizSize)
    readonly property real leadFixedWidth: leadCoreWithChevron + (showViz ? Theme.spacingXS + vizSize : 0)
    readonly property real maxLabelWidth: rawLabelWidth > 0 ? Math.max(0, availLeadWidth - leadFixedWidth - Theme.spacingXS) : 0
    readonly property real revealedLabelWidth: Math.min(rawLabelWidth, maxLabelWidth)
    readonly property real targetLeadingWidth: Math.min(availLeadWidth, leadFixedWidth + (revealedLabelWidth > 0 ? Theme.spacingXS + revealedLabelWidth : 0))

    property bool layoutReady: false
    readonly property bool spatialAnimEnabled: root.animationsActive && root.layoutReady
    property var shownPeekEntries: []
    property int shownExtraCount: 0
    property real shownBadgeWidth: 0
    property bool shownOtherLive: false

    property real animTrailingWidth: targetTrailingWidth
    property real animLeadingWidth: targetLeadingWidth
    property real inlineChevronReveal: showInlineChevron ? 1 : 0

    readonly property bool trailingVisuallyPresent: animTrailingWidth > 0.5
    readonly property real renderedTrailingWidth: trailingVisuallyPresent ? Math.min(maxSplitWidth, Math.max(0, animTrailingWidth)) : 0
    readonly property real renderedSeamGap: (trailingVisuallyPresent && animLeadingWidth > 0.5)
        ? seamGap * Math.min(1, renderedTrailingWidth / Math.max(1, Theme.spacingS))
        : 0
    readonly property real maxRenderedLeadWidth: Math.max(0, maxSplitWidth - (trailingVisuallyPresent ? renderedSeamGap + renderedTrailingWidth : 0))
    readonly property real renderedLeadingWidth: Math.min(maxRenderedLeadWidth, Math.max(0, animLeadingWidth))
    readonly property real splitWidth: renderedLeadingWidth + renderedSeamGap + renderedTrailingWidth
    readonly property real headerGroupWidth: prefixBlockWidth + splitWidth
    readonly property real headerGroupX: showListeningPrefix
        ? Math.max(0, Math.round((root.width - headerGroupWidth) / 2))
        : (I18n.isRtl ? Math.max(0, root.width - headerGroupWidth) : 0)

    Behavior on animTrailingWidth {
        enabled: root.spatialAnimEnabled
        DCommon.DAnim {
            id: trailingWidthAnim
            duration: Theme.expressiveDurations.expressiveEffects
            easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
        }
    }

    Behavior on animLeadingWidth {
        enabled: root.spatialAnimEnabled
        DCommon.DAnim {
            id: leadingWidthAnim
            duration: Theme.expressiveDurations.expressiveEffects
            easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
        }
    }

    Behavior on inlineChevronReveal {
        enabled: root.spatialAnimEnabled
        DCommon.DAnim {
            id: chevronRevealAnim
            duration: Theme.expressiveDurations.expressiveEffects
            easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
        }
    }

    onAnimTrailingWidthChanged: root.clearTrailingSnapshotIfSettled()

    readonly property real outerRadius: Theme.pillControls ? Theme.fullRadius(Theme.buttonHeightXS, Theme.buttonHeightXS) : Theme.cornerRadiusL
    readonly property real restInnerRadius: Math.min(outerRadius, Theme.innerRadius("xs"))
    readonly property real pressedInnerRadius: Math.min(outerRadius, Theme.innerRadius("s"))
    readonly property string hoverTooltipText: sourceStatusText()

    readonly property Item primaryButton: hasSource ? leadingSeg : null
    readonly property var panelButtons: primaryButton ? [primaryButton] : []
    readonly property var focusTargets: primaryButton ? [primaryButton] : []

    implicitHeight: Theme.buttonHeightXS

    onPlayerLiveChanged: {
        syncLayoutReady();
        if (!playerLive) {
            if (trailingWidthAnim.running)
                trailingWidthAnim.complete();
            if (leadingWidthAnim.running)
                leadingWidthAnim.complete();
            if (chevronRevealAnim.running)
                chevronRevealAnim.complete();
            if (leadJoinAnim.running)
                leadJoinAnim.complete();
            if (trailJoinAnim.running)
                trailJoinAnim.complete();
            clearTrailingSnapshotIfSettled();
            clearHoverState();
        }
    }

    onHasSourceChanged: {
        syncLayoutReady();
        if (!hasSource)
            clearHoverState();
    }

    onWidthChanged: syncLayoutReady()

    onActivePeekChanged: syncTrailingSnapshot()
    onActiveBadgeWidthChanged: syncTrailingSnapshot()
    onOtherSourcesLiveChanged: syncTrailingSnapshot()

    onShowTrailingChanged: {
        syncTrailingSnapshot();
        if (!showTrailing && !spatialAnimEnabled)
            clearTrailingSnapshotIfSettled();
        if (!showTrailing && !leadingSeg.hovered && !leadingSeg.visualFocus)
            clearHoverState();
    }

    onSourceKeyChanged: tooltipSuppressed = false

    onHoverTooltipTextChanged: {
        if (!stripTooltip.shown)
            return;
        if (hoverTooltipText === "" || root.tooltipSuppressed)
            root.dismissStripTooltip();
        else
            stripTooltip.text = hoverTooltipText;
    }

    function peekStackWidthFor(count) {
        if (count <= 0)
            return 0;
        return peekAvatarSize + (count - 1) * (peekAvatarSize - peekOverlap);
    }

    function badgeWidthFor(measureItem) {
        return Math.max(badgeHeight, Math.ceil(measureItem.implicitWidth) + badgePadH * 2);
    }

    function centerStatusIcon() {
        return root.activeStatus.icon;
    }

    function sourceStatusText() {
        const playersLabel = I18n.tr("Players", "Media player selection");
        if (!activeEntry)
            return labelText !== "" ? [labelText, playersLabel].join(" · ") : playersLabel;
        const st = root.activeStatus;
        const stateLabel = root.player.sourceStateLabel(st.stateKey);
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
        if (!root.playerLive || !root.hasSource)
            stripTooltip.text = "";
    }

    function presentPillTooltip() {
        if (!root.hasSource || !root.playerLive || root.tooltipSuppressed || !splitBox.visible)
            return;
        if (hoverTooltipText === "")
            return;
        stripTooltip.target = splitBox;
        stripTooltip.text = hoverTooltipText;
        stripTooltip.present(0);
    }

    function suppressPillTooltip() {
        root.tooltipSuppressed = true;
        dismissStripTooltip();
    }

    function handleSegmentHovered(isHovered) {
        if (isHovered) {
            if (!root.playerLive || root.hoverTooltipText === "" || root.tooltipSuppressed) {
                tooltipDwellTimer.stop();
                return;
            }
            tooltipDwellTimer.restart();
            return;
        }
        if (leadingSeg.hovered || (root.showTrailing && trailingSeg.hovered))
            return;
        root.tooltipSuppressed = false;
        root.dismissStripTooltip();
    }

    function handleSegmentVisualFocus(focused) {
        if (focused) {
            root.tooltipSuppressed = false;
            tooltipDwellTimer.stop();
            root.presentPillTooltip();
            return;
        }
        if (!leadingSeg.hovered && !(root.showTrailing && trailingSeg.hovered))
            root.dismissStripTooltip();
    }

    function syncLayoutReady() {
        if (!root.playerLive || !root.hasSource || root.width <= 0) {
            root.layoutReady = false;
            return;
        }
        if (root.layoutReady)
            return;
        Qt.callLater(() => {
            if (root.playerLive && root.hasSource && root.width > 0)
                root.layoutReady = true;
        });
    }

    function syncTrailingSnapshot() {
        if (!root.showTrailing)
            return;
        const items = root.activePeek.items ?? [];
        const prev = root.shownPeekEntries;
        let sameEntries = prev.length === items.length;
        if (sameEntries) {
            for (let i = 0; i < items.length; i++) {
                const appId = items[i]?.appId ?? "";
                const kind = items[i]?.kind ?? "mpris";
                if (prev[i]?.appId !== appId || prev[i]?.kind !== kind) {
                    sameEntries = false;
                    break;
                }
            }
        }
        if (!sameEntries) {
            const entries = new Array(items.length);
            for (let i = 0; i < items.length; i++) {
                entries[i] = {
                    appId: items[i]?.appId ?? "",
                    kind: items[i]?.kind ?? "mpris"
                };
            }
            root.shownPeekEntries = entries;
        }
        root.shownExtraCount = root.activePeek.extraCount;
        root.shownBadgeWidth = root.activeBadgeWidth;
        root.shownOtherLive = root.otherSourcesLive;
    }

    function clearTrailingSnapshotIfSettled() {
        if (root.showTrailing || root.animTrailingWidth > 0.5)
            return;
        if (root.shownPeekEntries.length > 0)
            root.shownPeekEntries = [];
        root.shownExtraCount = 0;
        root.shownBadgeWidth = 0;
        root.shownOtherLive = false;
    }

    Component.onCompleted: {
        syncTrailingSnapshot();
        syncLayoutReady();
    }

    Component.onDestruction: {
        root.clearHoverState();
        stripTooltip.text = "";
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
        id: prefixMeasure
        visible: false
        text: I18n.tr("Listening from", "Label before the active media player")
        font.pixelSize: Theme.fontSizeMedium
        wrapMode: Text.NoWrap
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
        id: oneDigitCountMeasure
        visible: false
        text: "+8"
        font.pixelSize: Theme.fontSizeSmall
        font.weight: Theme.fontWeightMedium
        wrapMode: Text.NoWrap
    }

    StyledText {
        id: multiDigitCountMeasure
        visible: false
        text: "+" + String(Math.max(10, root.otherCount)).replace(/\d/g, "8")
        font.pixelSize: Theme.fontSizeSmall
        font.weight: Theme.fontWeightMedium
        wrapMode: Text.NoWrap
    }

    Item {
        id: headerGroup

        x: root.headerGroupX
        width: root.headerGroupWidth
        height: Theme.buttonHeightXS
        visible: root.hasSource

        StyledText {
            id: listeningCaption

            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            width: root.prefixWidth
            visible: root.prefixWidth > 0
            text: I18n.tr("Listening from", "Label before the active media player")
            color: Theme.onSurfaceVariant
            font.pixelSize: Theme.fontSizeMedium
            wrapMode: Text.NoWrap
            elide: Text.ElideRight
        }

        Item {
            id: splitBox

            anchors.left: listeningCaption.visible ? listeningCaption.right : parent.left
            anchors.leftMargin: listeningCaption.visible ? Theme.spacingM : 0
            anchors.verticalCenter: parent.verticalCenter
            width: root.splitWidth
            height: Theme.buttonHeightXS

            StyledButton {
                id: leadingSeg

                readonly property string panelId: "players"
                readonly property bool singleActiveSheet: !root.showTrailing && root.sheetOpen
                readonly property real targetJoinRadius: !root.showTrailing ? root.outerRadius : ((pressed && Theme.shapeMorph) ? root.pressedInnerRadius : root.restInnerRadius)
                property real animJoinRadius: targetJoinRadius
                readonly property real clampedOuterRadius: Math.min(root.outerRadius, width / 2)
                readonly property real clampedJoinRadius: Math.min(animJoinRadius, width / 2)
                readonly property bool outerOnLeft: !I18n.isRtl
                readonly property color contentColor: !enabled ? Theme.onSurface_38 : (singleActiveSheet ? root.player.onAccentContainer : root.player.onAccentSecondaryContainer)

                x: I18n.isRtl ? (root.trailingVisuallyPresent ? root.renderedTrailingWidth + root.renderedSeamGap : 0) : 0
                width: root.renderedLeadingWidth
                height: parent.height
                visible: width > 0
                enabled: root.hasSource
                color: singleActiveSheet ? root.player.accentContainer : root.player.accentSecondaryContainer
                topLeftRadius: outerOnLeft ? clampedOuterRadius : clampedJoinRadius
                bottomLeftRadius: topLeftRadius
                topRightRadius: outerOnLeft ? clampedJoinRadius : clampedOuterRadius
                bottomRightRadius: topRightRadius
                Accessible.role: Accessible.Button
                Accessible.name: root.hoverTooltipText
                Accessible.checkable: true
                Accessible.checked: root.sheetOpen
                Accessible.onToggleAction: leadingSeg.click()

                onHoveredChanged: root.handleSegmentHovered(hovered)
                onVisualFocusChanged: root.handleSegmentVisualFocus(visualFocus)
                onPressedChanged: {
                    if (pressed)
                        root.suppressPillTooltip();
                }
                onClicked: {
                    root.suppressPillTooltip();
                    root.player.togglePanel(panelId, leadingSeg);
                }

                Behavior on animJoinRadius {
                    enabled: root.animationsActive
                    DCommon.DAnim {
                        id: leadJoinAnim
                        duration: Theme.expressiveDurations.expressiveEffects
                        easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
                    }
                }

                Behavior on color {
                    enabled: root.animationsActive
                    DCommon.DColorAnim {
                        duration: Theme.expressiveDurations.expressiveEffects
                        easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
                    }
                }

                StateLayer {
                    control: leadingSeg
                    disabled: !leadingSeg.enabled
                    stateColor: leadingSeg.contentColor
                    tooltipText: ""
                }

                FocusRing {
                    topLeftRadius: leadingSeg.topLeftRadius + Theme.focusRingOffset
                    topRightRadius: leadingSeg.topRightRadius + Theme.focusRingOffset
                    bottomLeftRadius: leadingSeg.bottomLeftRadius + Theme.focusRingOffset
                    bottomRightRadius: leadingSeg.bottomRightRadius + Theme.focusRingOffset
                    visible: leadingSeg.visualFocus
                    border.color: root.player.focusRing
                }

                Item {
                    anchors.verticalCenter: parent.verticalCenter
                    x: I18n.isRtl ? root.leadPadEnd : root.leadPadStart
                    width: Math.max(0, leadingSeg.width - root.leadPadStart - root.leadPadEnd)
                    height: parent.height
                    clip: true

                    Row {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.spacingXS

                        AppIcon {
                            id: leadAppIcon
                            anchors.verticalCenter: parent.verticalCenter
                            appId: root.activeEntry?.appId ?? ""
                            iconSize: Theme.iconSizeSmall
                            fallbackIconName: root.activeStatus.appFallbackIcon
                            fallbackIconColor: leadingSeg.contentColor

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
                            visible: root.revealedLabelWidth > 0
                            width: root.revealedLabelWidth
                            text: root.labelText
                            font.pixelSize: Theme.fontSizeSmall
                            font.weight: Theme.fontWeightMedium
                            wrapMode: Text.NoWrap
                            elide: Text.ElideRight
                            color: leadingSeg.contentColor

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
                            visible: root.showViz
                            width: root.vizSize
                            height: root.vizSize
                            maxBarHeight: Math.max(minBarHeight, height - Theme.spacingXXS)
                            isPlaying: root.showViz && root.activeStatus.cavaActive && root.playerLive && !Theme.reduceMotion
                            idleIconName: root.centerStatusIcon()
                            barColor: leadingSeg.contentColor

                            Behavior on barColor {
                                enabled: root.animationsActive
                                DCommon.DColorAnim {
                                    duration: Theme.expressiveDurations.expressiveEffects
                                    easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
                                }
                            }
                        }

                        DIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: root.inlineChevronReveal > 0.01
                            opacity: root.inlineChevronReveal
                            scale: 0.85 + 0.15 * root.inlineChevronReveal
                            name: "keyboard_arrow_down"
                            size: Theme.iconSizeSmall
                            color: leadingSeg.contentColor
                            rotation: root.sheetOpen ? 180 : 0

                            Behavior on rotation {
                                enabled: root.animationsActive
                                DCommon.DAnim {
                                    duration: Theme.expressiveDurations.expressiveFastSpatial
                                    easing.bezierCurve: Theme.expressiveCurves.expressiveFastSpatial
                                }
                            }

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
                    onPressed: {
                        root.suppressPillTooltip();
                        if (Window.activeFocusItem?.visualFocus)
                            leadingSeg.forceActiveFocus(Qt.MouseFocusReason);
                    }
                    onClicked: {
                        root.suppressPillTooltip();
                        root.player.toggleSourcePlayback(root.activeEntry);
                    }
                }
            }

            StyledButton {
                id: trailingSeg

                readonly property real targetJoinRadius: !root.showTrailing ? root.outerRadius : (!Theme.shapeMorph ? root.restInnerRadius : (pressed ? root.pressedInnerRadius : (root.sheetOpen ? root.outerRadius : root.restInnerRadius)))
                property real animJoinRadius: targetJoinRadius
                readonly property real clampedOuterRadius: Math.min(root.outerRadius, width / 2)
                readonly property real clampedJoinRadius: Math.min(animJoinRadius, width / 2)
                readonly property bool outerOnLeft: I18n.isRtl
                readonly property color contentColor: !enabled ? Theme.onSurface_38 : (root.sheetOpen ? root.player.onAccentContainer : root.player.onAccentSecondaryContainer)

                x: I18n.isRtl ? 0 : (parent.width - width)
                width: root.renderedTrailingWidth
                height: parent.height
                visible: root.trailingVisuallyPresent
                enabled: root.hasSource && root.showTrailing
                opacity: root.showTrailing ? 1 : Math.max(0, Math.min(1, width / Math.max(1, Theme.buttonHeightXS * 0.5)))
                clip: true
                focusPolicy: Qt.NoFocus
                color: root.sheetOpen ? root.player.accentContainer : root.player.accentSecondaryContainer
                topLeftRadius: outerOnLeft ? clampedOuterRadius : clampedJoinRadius
                bottomLeftRadius: topLeftRadius
                topRightRadius: outerOnLeft ? clampedJoinRadius : clampedOuterRadius
                bottomRightRadius: topRightRadius
                Accessible.ignored: true

                onHoveredChanged: root.handleSegmentHovered(hovered)
                onPressedChanged: {
                    if (pressed)
                        root.suppressPillTooltip();
                }
                onClicked: {
                    root.suppressPillTooltip();
                    root.player.togglePanel("players", leadingSeg);
                }

                Behavior on animJoinRadius {
                    enabled: root.animationsActive
                    DCommon.DAnim {
                        id: trailJoinAnim
                        duration: Theme.expressiveDurations.expressiveEffects
                        easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
                    }
                }

                Behavior on color {
                    enabled: root.animationsActive
                    DCommon.DColorAnim {
                        duration: Theme.expressiveDurations.expressiveEffects
                        easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
                    }
                }

                StateLayer {
                    control: trailingSeg
                    disabled: !trailingSeg.enabled
                    stateColor: trailingSeg.contentColor
                    tooltipText: ""
                }

                Row {
                    id: trailContentRow

                    readonly property real fadeFloor: Theme.buttonHeightXS * 0.65
                    readonly property real fullContentWidth: Math.max(fadeFloor + 1, implicitWidth + root.trailPadH)

                    anchors.centerIn: parent
                    spacing: Theme.spacingXS
                    opacity: root.showTrailing ? 1 : Math.max(0, Math.min(1, (trailingSeg.width - fadeFloor) / (fullContentWidth - fadeFloor)))
                    scale: 0.85 + 0.15 * opacity

                    Item {
                        id: peekStack

                        anchors.verticalCenter: parent.verticalCenter
                        visible: root.shownPeekEntries.length > 0
                        width: root.peekStackWidthFor(root.shownPeekEntries.length)
                        height: root.peekAvatarSize

                        Repeater {
                            model: root.shownPeekEntries

                            Rectangle {
                                required property int index
                                required property var modelData
                                readonly property real step: root.peekAvatarSize - root.peekOverlap

                                x: I18n.isRtl ? (root.shownPeekEntries.length - 1 - index) * step : index * step
                                z: root.shownPeekEntries.length - index
                                width: root.peekAvatarSize
                                height: width
                                radius: Theme.fullRadius(width, height)
                                color: Theme.surfaceContainerHigh
                                border.width: Theme.outlineWidth
                                border.color: trailingSeg.color

                                AppIcon {
                                    anchors.centerIn: parent
                                    appId: modelData?.appId ?? ""
                                    iconSize: root.peekIconSize
                                    fallbackIconName: modelData?.kind === "mpris" ? "music_note" : "volume_up"
                                    fallbackIconColor: Theme.onSurface
                                }
                            }
                        }

                        Rectangle {
                            visible: root.shownOtherLive && root.shownExtraCount === 0
                            width: root.liveDotSize
                            height: width
                            radius: width / 2
                            anchors.right: parent.right
                            anchors.rightMargin: -Theme.spacingXXS
                            anchors.top: parent.top
                            anchors.topMargin: -Theme.spacingXXS
                            z: root.shownPeekEntries.length + 1
                            color: root.player.accent
                            border.width: Theme.outlineWidth
                            border.color: trailingSeg.color
                        }
                    }

                    Rectangle {
                        id: extraBadge

                        readonly property bool liveHighlight: root.shownOtherLive && !root.sheetOpen

                        anchors.verticalCenter: parent.verticalCenter
                        visible: root.shownExtraCount > 0
                        width: root.shownBadgeWidth
                        height: root.badgeHeight
                        radius: Theme.fullRadius(width, height)
                        color: liveHighlight ? root.player.accent : Theme.withAlpha(trailingSeg.contentColor, Theme.tonalTintAlpha)

                        StyledText {
                            anchors.centerIn: parent
                            text: "+" + root.shownExtraCount
                            font.pixelSize: Theme.fontSizeSmall
                            font.weight: Theme.fontWeightMedium
                            wrapMode: Text.NoWrap
                            color: extraBadge.liveHighlight ? root.player.onAccent : trailingSeg.contentColor
                        }
                    }

                    DIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        name: "keyboard_arrow_down"
                        size: Theme.iconSizeSmall
                        color: trailingSeg.contentColor
                        rotation: root.sheetOpen ? 180 : 0

                        Behavior on rotation {
                            enabled: root.animationsActive
                            DCommon.DAnim {
                                duration: Theme.expressiveDurations.expressiveFastSpatial
                                easing.bezierCurve: Theme.expressiveCurves.expressiveFastSpatial
                            }
                        }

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
        }
    }
}
