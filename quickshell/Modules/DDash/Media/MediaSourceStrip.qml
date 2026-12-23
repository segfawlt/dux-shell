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
import "../../../DCommon/Common/FocusNavigation.js" as FocusNavigation
import "../../../DCommon/Common/WheelInput.js" as WheelInput

Item {
    id: root

    required property var player
    property bool showListeningPrefix: true

    LayoutMirroring.enabled: I18n.isRtl
    LayoutMirroring.childrenInherit: true

    readonly property var sources: root.player.mediaSources ?? []
    readonly property bool multiSource: sources.length >= 2
    readonly property int activeIndex: MediaSources.activeSourceIndex(sources, root.player.activeSourceKey ?? "")
    readonly property string activeKey: (activeIndex >= 0 && activeIndex < sources.length) ? (sources[activeIndex]?.key ?? "") : ""
    readonly property bool playerLive: !!root.player.live
    property int segmentRevision: 0
    property bool animationsReady: false
    readonly property bool animationsActive: root.animationsReady && root.playerLive && !Theme.reduceMotion
    readonly property var spatialSpring: Theme.springPreset("defaultSpatial")
    property var hoveredSegment: null
    property string suppressedTooltipKey: ""
    property var activeTooltipSegment: null
    property int windowStart: 0

    readonly property real segmentSpacing: Theme.pillControls ? Theme.groupedListGap : Theme.spacingXS
    readonly property real compactContentWidth: Theme.iconSizeSmall
    readonly property real fullSegmentWidth: Theme.iconSizeSmall + Theme.spacingS * 2
    readonly property real overflowSegmentWidth: Theme.iconSizeSmall + (Theme.spacingS + Theme.spacingXXS) * 2
    readonly property real minActiveSegmentWidth: Theme.buttonHeightM * 2
    readonly property real comfortActiveSegmentWidth: minActiveSegmentWidth + Theme.spacingM * 2 + Theme.spacingXS
    readonly property real minLabeledSegmentWidth: Theme.buttonHeightS * 2
    readonly property real maxLabeledSegmentWidth: maxActiveSegmentWidth
    readonly property real maxActiveSegmentWidth: Math.max(comfortActiveSegmentWidth, Math.round(width * DashMetrics.mediaSourceActiveWidthRatio))
    readonly property real liveDotSize: Theme.spacingXS + Theme.spacingXXS
    readonly property real liveDotOverlap: Theme.spacingXS
    readonly property var stripMetrics: ({
        gap: segmentSpacing,
        fullWidth: fullSegmentWidth,
        overflowWidth: overflowSegmentWidth,
        minActiveWidth: minActiveSegmentWidth,
        comfortActiveWidth: comfortActiveSegmentWidth,
        minLabeledWidth: minLabeledSegmentWidth,
        maxLabeledWidth: maxLabeledSegmentWidth,
        maxActiveWidth: maxActiveSegmentWidth
    })
    readonly property var stripLayout: MediaSources.layoutSourceStrip(sources.length, activeIndex, width, stripMetrics, windowStart)
    readonly property bool anyHiddenSourceLive: {
        const hidden = stripLayout.hiddenIndices ?? [];
        for (let i = 0; i < hidden.length; i++) {
            if (isSourceEntryLive(sources[hidden[i]]))
                return true;
        }
        return false;
    }

    readonly property int visualFirstIndex: {
        if (segmentRevision < 0 || !multiSource)
            return -1;
        for (let i = 0; i < segRepeater.count; i++) {
            const slot = segRepeater.itemAt(i) as SegmentSlot;
            if (slot && slot.rawSegWidth > 0)
                return i;
        }
        return -1;
    }
    readonly property int visualLastIndex: {
        if (segmentRevision < 0 || !multiSource)
            return -1;
        for (let i = segRepeater.count - 1; i >= 0; i--) {
            const slot = segRepeater.itemAt(i) as SegmentSlot;
            if (slot && slot.rawSegWidth > 0)
                return i;
        }
        return -1;
    }
    readonly property bool overflowVisuallyPresent: multiSource && overflowSlot.rawSegWidth > 0
    readonly property real rawTotalWidth: {
        if (segmentRevision < 0 || !multiSource)
            return 0;
        let sum = overflowSlot.rawSegWidth;
        for (let i = 0; i < segRepeater.count; i++) {
            const slot = segRepeater.itemAt(i) as SegmentSlot;
            if (slot)
                sum += slot.rawSlotWidth;
        }
        return sum;
    }
    readonly property real budgetScale: (width > 0 && rawTotalWidth > width) ? (width / rawTotalWidth) : 1
    readonly property bool anySpringRunning: {
        if (segmentRevision < 0 || !multiSource)
            return false;
        if (overflowSlot.springRunning)
            return true;
        for (let i = 0; i < segRepeater.count; i++) {
            const slot = segRepeater.itemAt(i) as SegmentSlot;
            if (slot && slot.springRunning)
                return true;
        }
        return false;
    }

    readonly property Item primaryButton: {
        if (segmentRevision < 0)
            return null;
        if (multiSource)
            return segmentAt(activeIndex) ?? segmentAt(stripLayout.start) ?? segmentAt(0);
        return showListeningPrefix ? singlePlayerButton : null;
    }
    readonly property var panelButtons: multiSource
        ? [primaryButton, overflowSeg].filter(Boolean)
        : (primaryButton ? [primaryButton] : [])
    readonly property var focusTargets: {
        if (segmentRevision < 0)
            return [];
        if (!multiSource)
            return primaryButton ? [primaryButton] : [];
        const items = [];
        for (let i = 0; i < segRepeater.count; i++) {
            const seg = segmentAt(i);
            if (seg && seg.visible && seg.enabled)
                items.push(seg);
        }
        if (overflowSlot.visible && overflowSeg.visible && overflowSeg.enabled)
            items.push(overflowSeg);
        return items;
    }

    implicitHeight: multiSource
        ? (showListeningPrefix ? listeningCaption.implicitHeight + Theme.spacingS + Theme.buttonHeightXS : Theme.buttonHeightXS)
        : Theme.buttonHeightXS

    onPlayerLiveChanged: {
        if (!playerLive)
            clearHoverState();
    }

    onMultiSourceChanged: {
        syncWindowStart();
        if (!multiSource) {
            animationsReady = false;
            clearHoverState();
            return;
        }
        scheduleAnimationsReady();
    }

    onSourcesChanged: syncWindowStart()
    onActiveIndexChanged: syncWindowStart()
    onWidthChanged: {
        syncWindowStart();
        scheduleAnimationsReady();
    }
    onSegmentSpacingChanged: syncWindowStart()

    onAnySpringRunningChanged: {
        if (anySpringRunning)
            stripTooltip.dismiss();
        else
            realignStripTooltip();
    }

    Component.onCompleted: {
        syncWindowStart();
        scheduleAnimationsReady();
    }

    function scheduleAnimationsReady() {
        if (animationsReady || !multiSource || width <= 0)
            return;
        Qt.callLater(() => {
            if (root.multiSource && root.width > 0)
                root.animationsReady = true;
        });
    }

    function segmentAt(idx) {
        if (segmentRevision < 0 || idx < 0 || idx >= segRepeater.count)
            return null;
        const slot = segRepeater.itemAt(idx) as SegmentSlot;
        return slot?.segment ?? null;
    }

    function syncWindowStart() {
        if (!multiSource) {
            if (windowStart !== 0)
                windowStart = 0;
            return;
        }
        if (width <= 0)
            return;
        const next = MediaSources.layoutSourceStrip(sources.length, activeIndex, width, stripMetrics, windowStart).start;
        if (next !== windowStart)
            windowStart = next;
    }

    function entryStatus(entry) {
        if (!entry)
            return MediaSources.resolveSourceStatus(null);
        const isMpris = entry.kind === "mpris" && !!entry.player;
        const stream = entry.stream ?? null;
        const audio = stream?.audio ?? null;
        const hasStreamAudio = !!audio;
        const streamMuted = hasStreamAudio && !!audio.muted;
        const streamVolume = hasStreamAudio ? AudioService.getNodeVolume(stream) : 0;
        if (isMpris) {
            const p = entry.player;
            const pb = p.playbackState === MprisPlaybackState.Playing
                ? "playing"
                : (p.playbackState === MprisPlaybackState.Paused ? "paused" : "stopped");
            const id = String(p.identity ?? "").toLowerCase();
            const isChrome = id.includes("chrome") || id.includes("chromium");
            const isActPlayer = !root.player.streamFocused && p === root.player.activePlayer;
            const playerVolSupported = isActPlayer ? !!root.player.usePlayerVolume : (!!p.volumeSupported && !isChrome);
            const playerVol = isActPlayer ? root.player.currentVolume : (p.volume ?? 1);
            const playerVolumeMuted = playerVolSupported && !(playerVol > 0);
            return MediaSources.resolveSourceStatus({
                kind: "mpris",
                playbackState: pb,
                hasStreamAudio: hasStreamAudio,
                streamMuted: streamMuted,
                streamVolume: streamVolume,
                held: false,
                playerVolumeMuted: playerVolumeMuted
            });
        }
        return MediaSources.resolveSourceStatus({
            kind: "stream",
            playbackState: "stopped",
            hasStreamAudio: hasStreamAudio,
            streamMuted: streamMuted,
            streamVolume: streamVolume,
            held: !!entry.held,
            playerVolumeMuted: false
        });
    }

    function isSourceEntryLive(entry) {
        return entryStatus(entry).live;
    }

    function sourceStatusText(entry, isActiveCenter, precomputedStatus) {
        if (!entry)
            return "";
        const st = precomputedStatus ?? entryStatus(entry);
        let stateLabel = I18n.tr("Stopped");
        if (st.stateKey === "playing")
            stateLabel = I18n.tr("Playing", "Audio output currently playing media");
        else if (st.stateKey === "paused")
            stateLabel = I18n.tr("Paused");
        else if (st.stateKey === "muted")
            stateLabel = I18n.tr("Muted");
        else if (st.stateKey === "active")
            stateLabel = I18n.tr("Active", "Unmuted audio stream status");
        const base = entry.tooltip || entry.chipLabel || "";
        return isActiveCenter
            ? [base, stateLabel, I18n.tr("Players", "Media player selection")].filter(Boolean).join(" · ")
            : [base, stateLabel].filter(Boolean).join(" · ");
    }

    function dismissStripTooltip() {
        tooltipDwellTimer.stop();
        root.activeTooltipSegment = null;
        stripTooltip.dismiss();
        stripTooltip.target = null;
    }

    function clearHoverState() {
        root.hoveredSegment = null;
        root.suppressedTooltipKey = "";
        dismissStripTooltip();
    }

    function presentSegmentTooltip(seg) {
        if (!seg || !seg.visible || !seg.enabled || !root.multiSource || !root.playerLive)
            return;
        const tip = seg.hoverTooltipText;
        if (tip === "" || (seg.sourceKey !== "" && seg.sourceKey === root.suppressedTooltipKey))
            return;
        root.activeTooltipSegment = seg;
        stripTooltip.target = seg;
        stripTooltip.text = tip;
        stripTooltip.present(0);
    }

    function realignStripTooltip() {
        if (root.anySpringRunning)
            return;
        const seg = root.activeTooltipSegment;
        if (!seg || (!seg.visualFocus && root.hoveredSegment !== seg))
            return;
        presentSegmentTooltip(seg);
    }

    function handleSegmentHover(seg) {
        const key = seg.sourceKey;
        if (seg.hovered) {
            if (root.suppressedTooltipKey !== "" && root.suppressedTooltipKey !== key)
                root.suppressedTooltipKey = "";
            root.hoveredSegment = seg;
            if (root.activeTooltipSegment !== seg) {
                root.activeTooltipSegment = null;
                stripTooltip.dismiss();
            }
            if (!root.multiSource || !root.playerLive || seg.hoverTooltipText === "" || (key !== "" && key === root.suppressedTooltipKey)) {
                tooltipDwellTimer.stop();
                return;
            }
            tooltipDwellTimer.restart();
            return;
        }
        if (root.hoveredSegment === seg) {
            root.hoveredSegment = null;
            if (root.suppressedTooltipKey === key)
                root.suppressedTooltipKey = "";
            dismissStripTooltip();
        }
    }

    function suppressSegmentTooltip(key) {
        root.suppressedTooltipKey = key ?? "";
        dismissStripTooltip();
    }

    function handleSegmentFocus(seg) {
        const key = seg.sourceKey;
        if (seg.visualFocus) {
            if (root.suppressedTooltipKey !== "" && root.suppressedTooltipKey !== key)
                root.suppressedTooltipKey = "";
            if (root.multiSource && root.playerLive && seg.hoverTooltipText !== "" && (key === "" || key !== root.suppressedTooltipKey)) {
                tooltipDwellTimer.stop();
                root.activeTooltipSegment = seg;
                if (root.anySpringRunning)
                    stripTooltip.dismiss();
                else
                    presentSegmentTooltip(seg);
            }
            return;
        }
        if (root.suppressedTooltipKey === key && root.hoveredSegment !== seg)
            root.suppressedTooltipKey = "";
        if (root.activeTooltipSegment === seg && root.hoveredSegment !== seg)
            dismissStripTooltip();
    }

    function handleSegmentTooltipTextChanged(seg) {
        const tip = seg.hoverTooltipText;
        if (root.hoveredSegment === seg && tip === "")
            tooltipDwellTimer.stop();
        if (root.activeTooltipSegment !== seg || !stripTooltip.shown)
            return;
        if (tip === "" || (seg.sourceKey !== "" && seg.sourceKey === root.suppressedTooltipKey)) {
            dismissStripTooltip();
            return;
        }
        stripTooltip.text = tip;
    }

    function handleSegmentDestroyed(seg) {
        if (root.suppressedTooltipKey !== "" && root.suppressedTooltipKey === seg.sourceKey)
            root.suppressedTooltipKey = "";
        if (root.hoveredSegment === seg) {
            tooltipDwellTimer.stop();
            root.hoveredSegment = null;
        }
        if (root.activeTooltipSegment === seg)
            dismissStripTooltip();
    }

    function handleStripHorizontalKey(event) {
        if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
            return false;
        if (event.key !== Qt.Key_Left && event.key !== Qt.Key_Right)
            return false;
        const backwards = (event.key === Qt.Key_Left) !== I18n.isRtl;
        const startIdx = root.stripLayout.start;
        const startSeg = root.segmentAt(startIdx);
        if (backwards && startIdx > 0 && startSeg && FocusNavigation.containsFocus(startSeg)) {
            const targetIdx = startIdx - 1;
            const entry = root.sources[targetIdx];
            if (entry) {
                root.dismissStripTooltip();
                root.player.activateSource(entry);
                Qt.callLater(() => FocusNavigation.focusItem(root.segmentAt(targetIdx), true));
            }
            return true;
        }
        return FocusNavigation.handleHorizontalKey(event, root.focusTargets, I18n.isRtl);
    }

    Timer {
        id: tooltipDwellTimer

        interval: Theme.tooltipDelay
        repeat: false
        onTriggered: {
            if (!root.anySpringRunning)
                root.presentSegmentTooltip(root.hoveredSegment);
        }
    }

    DTooltipHost {
        id: stripTooltip
        side: "top"
        enabled: root.multiSource && root.playerLive
    }

    Row {
        id: singleRow
        anchors.centerIn: root.showListeningPrefix ? parent : undefined
        anchors.left: root.showListeningPrefix ? undefined : parent.left
        anchors.right: root.showListeningPrefix ? undefined : parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.spacingM
        visible: !root.multiSource

        StyledText {
            id: sourceLabel
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, root.width / 2)
            visible: root.showListeningPrefix
            text: I18n.tr("Listening from", "Label before the active media player")
            color: Theme.onSurfaceVariant
            font.pixelSize: Theme.fontSizeMedium
            wrapMode: Text.NoWrap
            elide: Text.ElideRight
        }

        DButton {
            id: singlePlayerButton

            readonly property string panelId: "players"

            visible: root.showListeningPrefix
            focusRingColor: root.player.focusRing
            anchors.verticalCenter: parent.verticalCenter
            maximumWidth: Math.max(0, root.width - sourceLabel.width - parent.spacing)
            buttonHeight: Theme.buttonHeightXS
            horizontalPadding: Theme.spacingL
            text: root.player.presentation?.identity ?? ""
            backgroundColor: root.player.accentSecondaryContainer
            textColor: root.player.onAccentSecondaryContainer
            tooltipText: I18n.tr("Players", "Media player selection")
            tooltipSide: "top"
            Accessible.name: tooltipText + ": " + text
            onClicked: root.player.togglePanel(panelId, singlePlayerButton)
        }

        StyledText {
            visible: !root.showListeningPrefix
            width: parent.width
            anchors.verticalCenter: parent.verticalCenter
            text: root.player.presentation?.identity ?? ""
            color: Theme.onSurfaceVariant
            font.pixelSize: Theme.fontSizeMedium
            font.weight: Theme.fontWeightMedium
            wrapMode: Text.NoWrap
            elide: Text.ElideRight
        }
    }

    Item {
        id: multiRoot
        anchors.fill: parent
        visible: root.multiSource

        WheelHandler {
            property real wheelRemainder: 0

            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            enabled: root.multiSource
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
            visible: root.showListeningPrefix
            text: I18n.tr("Listening from", "Label before the active media player")
            color: Theme.onSurfaceVariant
            font.pixelSize: Theme.fontSizeMedium
            font.weight: Theme.fontWeightMedium
            wrapMode: Text.NoWrap
            elide: Text.ElideRight
        }

        Row {
            id: segmentRow

            anchors.bottom: parent.bottom
            anchors.horizontalCenter: root.showListeningPrefix ? parent.horizontalCenter : undefined
            anchors.left: root.showListeningPrefix ? undefined : parent.left
            height: Theme.buttonHeightXS
            spacing: 0
            clip: false
            Keys.onPressed: event => event.accepted = root.handleStripHorizontalKey(event)

            Repeater {
                id: segRepeater

                model: root.sources.length
                onItemAdded: root.segmentRevision++
                onItemRemoved: root.segmentRevision++

                delegate: SegmentSlot {
                    segmentHeight: segmentRow.height
                }
            }

            Item {
                id: overflowSlot

                readonly property real targetWidth: root.stripLayout.showOverflow ? root.stripLayout.overflowWidth : 0
                readonly property real rawSegWidth: Math.max(0, Math.round(overflowWidthSpring.value))
                readonly property bool springRunning: overflowWidthSpring.running

                onTargetWidthChanged: overflowWidthSpring.retarget(targetWidth)

                width: Math.floor(rawSegWidth * root.budgetScale)
                height: segmentRow.height
                visible: targetWidth > 0 || width > 0

                SpringMotion {
                    id: overflowWidthSpring
                    enabled: root.animationsActive
                    stiffness: root.spatialSpring.stiffness
                    damping: root.spatialSpring.damping
                    positionEpsilon: 0.5
                    velocityEpsilon: 0.5
                    Component.onCompleted: snapTo(overflowSlot.targetWidth)
                }

                DButtonGroupSegment {
                    id: overflowSeg

                    readonly property string panelId: "players"
                    readonly property string sourceKey: "__overflow__"
                    readonly property bool isHidden: !root.stripLayout.showOverflow
                    readonly property bool sheetOpen: root.player.panel === panelId && root.player.panelOpener === overflowSeg
                    readonly property string hoverTooltipText: root.stripLayout.hiddenCount > 0
                        ? [I18n.tr("Players", "Media player selection"), "+" + root.stripLayout.hiddenCount].join(" · ")
                        : I18n.tr("Players", "Media player selection")

                    onIsHiddenChanged: {
                        if (isHidden && overflowSeg.activeFocus) {
                            Qt.callLater(() => {
                                const fallback = root.primaryButton;
                                if (fallback && fallback !== overflowSeg && fallback.visible && fallback.enabled)
                                    fallback.forceActiveFocus(Qt.OtherFocusReason);
                            });
                        }
                    }

                    anchors.left: parent.left
                    checkable: false
                    checked: overflowSeg.sheetOpen
                    first: root.visualFirstIndex < 0
                    last: true
                    height: overflowSlot.height
                    width: overflowSlot.width
                    visible: overflowSlot.visible
                    enabled: !overflowSeg.isHidden
                    animateShape: root.animationsActive
                    animateColor: root.animationsActive
                    selectedColor: root.player.accentContainer
                    selectedContentColor: root.player.onAccentContainer
                    unselectedColor: root.player.accentSecondaryContainer
                    unselectedContentColor: root.player.onAccentSecondaryContainer
                    focusRingColor: root.player.focusRing
                    tooltipText: ""
                    Accessible.role: Accessible.Button
                    Accessible.name: overflowSeg.hoverTooltipText
                    onHoveredChanged: root.handleSegmentHover(overflowSeg)
                    onVisualFocusChanged: root.handleSegmentFocus(overflowSeg)
                    onHoverTooltipTextChanged: root.handleSegmentTooltipTextChanged(overflowSeg)
                    onPressedChanged: {
                        if (overflowSeg.pressed)
                            root.suppressSegmentTooltip(overflowSeg.sourceKey);
                    }
                    onClicked: {
                        root.suppressSegmentTooltip(overflowSeg.sourceKey);
                        root.player.togglePanel(panelId, overflowSeg);
                    }
                    Component.onDestruction: root.handleSegmentDestroyed(overflowSeg)

                    Item {
                        anchors.fill: parent
                        clip: true

                        DIcon {
                            id: moreIcon

                            anchors.centerIn: parent
                            name: "more_horiz"
                            size: Theme.iconSizeSmall
                            color: overflowSeg.contentColor

                            Behavior on color {
                                enabled: root.animationsActive
                                DCommon.DColorAnim {
                                    duration: Theme.expressiveDurations.expressiveEffects
                                    easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
                                }
                            }
                        }

                        Rectangle {
                            visible: root.anyHiddenSourceLive && overflowSeg.width >= Theme.iconSizeSmall
                            width: root.liveDotSize
                            height: root.liveDotSize
                            radius: width / 2
                            anchors.right: moreIcon.right
                            anchors.rightMargin: -Theme.spacingXXS
                            anchors.top: moreIcon.top
                            anchors.topMargin: -Theme.spacingXXS
                            color: root.player.accent
                            border.width: Theme.outlineWidth
                            border.color: overflowSeg.color
                        }
                    }
                }
            }
        }
    }

    component SegmentSlot: Item {
        id: slot

        required property int index
        required property real segmentHeight

        readonly property SourceSegment segment: seg
        readonly property real rawSegWidth: seg.rawWidth
        readonly property bool hasTrailingGap: ((slot.index >= root.visualFirstIndex && slot.index < root.visualLastIndex)
            || (slot.index === root.visualLastIndex && root.overflowVisuallyPresent)) && rawSegWidth > 0
        readonly property real rawGap: hasTrailingGap
            ? Math.round(root.segmentSpacing * Math.min(1, rawSegWidth / Math.max(1, root.fullSegmentWidth)))
            : 0
        readonly property real rawSlotWidth: rawSegWidth + rawGap
        readonly property real scaledGap: Math.min(width, Math.floor(rawGap * root.budgetScale))
        readonly property bool springRunning: seg.springRunning

        width: Math.floor(rawSlotWidth * root.budgetScale)
        height: segmentHeight
        visible: seg.targetWidth > 0 || width > 0

        SourceSegment {
            id: seg

            anchors.left: parent.left
            index: slot.index
            segmentHeight: slot.segmentHeight
            renderedWidth: Math.max(0, slot.width - slot.scaledGap)
        }
    }

    component SourceSegment: DButtonGroupSegment {
        id: seg

        required property int index
        required property real segmentHeight
        required property real renderedWidth

        readonly property string panelId: "players"
        readonly property var sourceEntry: root.sources[index] ?? null
        readonly property var slotInfo: root.stripLayout.slots[index] ?? null
        readonly property string tier: slotInfo?.tier ?? "hidden"
        readonly property bool isHidden: tier === "hidden"
        readonly property bool isSelected: tier === "active" || (!!sourceEntry && sourceEntry.key === root.activeKey && !isHidden)
        readonly property bool isLabeled: !isSelected && tier === "labeled"
        readonly property bool showLabel: isSelected || isLabeled
        readonly property bool isMpris: sourceEntry?.kind === "mpris" && !!sourceEntry?.player
        readonly property var status: root.entryStatus(sourceEntry)
        readonly property bool isLive: status.live
        readonly property bool cavaActive: status.cavaActive
        readonly property bool sheetOpen: root.player.panel === panelId && root.player.panelOpener !== overflowSeg
        readonly property string labelText: sourceEntry?.chipLabel ?? root.player.presentation?.identity ?? ""
        readonly property real slotWidthCap: slotInfo?.targetWidth ?? (isSelected ? root.maxActiveSegmentWidth : root.fullSegmentWidth)
        readonly property real padH: showLabel ? Theme.spacingM : Theme.spacingS
        readonly property real compactContentWidth: root.compactContentWidth
        readonly property real vizSize: Theme.iconSizeSmall - Theme.spacingXXS
        readonly property real maxLabelWidth: {
            if (isSelected)
                return Math.max(0, slotWidthCap - padH * 2 - compactContentWidth - Theme.spacingXS * 3 - vizSize - Theme.iconSizeSmall);
            if (isLabeled)
                return Math.max(0, slotWidthCap - padH * 2 - compactContentWidth - Theme.spacingXS * 2 - vizSize);
            return 0;
        }
        readonly property real revealedLabelWidth: Math.min(Math.ceil(labelMetrics.advanceWidth), maxLabelWidth)
        readonly property real labelExtraWidth: revealedLabelWidth > 0 ? (Theme.spacingXS + revealedLabelWidth) : 0
        readonly property real vizExtraWidth: Theme.spacingXS + vizSize
        readonly property real chevronExtraWidth: Theme.spacingXS + Theme.iconSizeSmall
        readonly property string sourceKey: sourceEntry?.key ?? ""
        readonly property string hoverTooltipText: root.sourceStatusText(sourceEntry, isSelected, status)
        readonly property real targetWidth: {
            if (isHidden)
                return 0;
            if (isSelected)
                return Math.min(slotWidthCap, Math.round(compactContentWidth + labelExtraWidth + vizExtraWidth + chevronExtraWidth + padH * 2));
            if (isLabeled)
                return Math.min(slotWidthCap, Math.round(compactContentWidth + labelExtraWidth + vizExtraWidth + padH * 2));
            return slotInfo?.targetWidth ?? root.fullSegmentWidth;
        }
        readonly property real rawWidth: Math.max(0, Math.round(widthSpring.value))
        readonly property bool springRunning: widthSpring.running

        property real labelReveal: showLabel ? 1 : 0
        property real chevronReveal: isSelected ? 1 : 0

        onTargetWidthChanged: widthSpring.retarget(targetWidth)
        onIsHiddenChanged: {
            if (isHidden && seg.activeFocus) {
                Qt.callLater(() => {
                    const fallback = root.primaryButton;
                    if (fallback && fallback !== seg && fallback.visible && fallback.enabled)
                        fallback.forceActiveFocus(Qt.OtherFocusReason);
                });
            }
        }

        SpringMotion {
            id: widthSpring
            enabled: root.animationsActive
            stiffness: root.spatialSpring.stiffness
            damping: root.spatialSpring.damping
            positionEpsilon: 0.5
            velocityEpsilon: 0.5
            Component.onCompleted: snapTo(seg.targetWidth)
        }

        Behavior on labelReveal {
            enabled: root.animationsActive
            DCommon.DAnim {
                duration: Theme.expressiveDurations.expressiveEffects
                easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
            }
        }

        Behavior on chevronReveal {
            enabled: root.animationsActive
            DCommon.DAnim {
                duration: Theme.expressiveDurations.expressiveEffects
                easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
            }
        }

        StyledTextMetrics {
            id: labelMetrics
            font.pixelSize: Theme.fontSizeSmall
            font.weight: Theme.fontWeightMedium
            text: seg.labelText
        }

        checkable: false
        checked: seg.isSelected
        first: seg.index === root.visualFirstIndex
        last: !root.overflowVisuallyPresent && seg.index === root.visualLastIndex
        height: segmentHeight
        width: seg.renderedWidth
        visible: seg.targetWidth > 0 || seg.renderedWidth > 0
        enabled: !seg.isHidden
        animateShape: root.animationsActive
        animateColor: root.animationsActive
        selectedColor: root.player.accentContainer
        selectedContentColor: root.player.onAccentContainer
        unselectedColor: root.player.accentSecondaryContainer
        unselectedContentColor: root.player.onAccentSecondaryContainer
        focusRingColor: root.player.focusRing
        tooltipText: ""
        Accessible.role: Accessible.RadioButton
        Accessible.name: seg.hoverTooltipText
        onHoveredChanged: root.handleSegmentHover(seg)
        onVisualFocusChanged: root.handleSegmentFocus(seg)
        onHoverTooltipTextChanged: root.handleSegmentTooltipTextChanged(seg)
        onPressedChanged: {
            if (seg.pressed)
                root.suppressSegmentTooltip(seg.sourceKey);
        }
        onClicked: {
            root.suppressSegmentTooltip(seg.sourceKey);
            if (seg.isSelected)
                root.player.togglePanel(panelId, seg);
            else if (seg.sourceEntry && (seg.isMpris || !!seg.sourceEntry.stream))
                root.player.activateSource(seg.sourceEntry);
        }
        Component.onDestruction: root.handleSegmentDestroyed(seg)

        Item {
            id: contentWrap

            anchors.centerIn: parent
            visible: !seg.isHidden
            clip: true
            implicitWidth: Math.min(Math.max(Math.min(seg.width, seg.compactContentWidth), seg.width - seg.padH * 2), segRow.implicitWidth)
            implicitHeight: segRow.implicitHeight

            Row {
                id: segRow

                anchors.left: parent.left
                spacing: 0
                opacity: (seg.showLabel || seg.isLive) ? 1 : DashMetrics.mutedAlpha

                Behavior on opacity {
                    enabled: root.animationsActive
                    DCommon.DAnim {
                        duration: Theme.expressiveDurations.expressiveEffects
                        easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
                    }
                }

                AppIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    appId: seg.sourceEntry?.appId ?? ""
                    iconSize: Theme.iconSizeSmall
                    fallbackIconName: seg.status.appFallbackIcon
                    fallbackIconColor: seg.contentColor

                    Behavior on fallbackIconColor {
                        enabled: root.animationsActive
                        DCommon.DColorAnim {
                            duration: Theme.expressiveDurations.expressiveEffects
                            easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
                        }
                    }
                }

                Item {
                    visible: segLabelSlot.visible && seg.labelExtraWidth > 0
                    width: Math.round(Theme.spacingXS * seg.labelReveal)
                    height: Theme.outlineWidth
                }

                Item {
                    id: segLabelSlot

                    anchors.verticalCenter: parent.verticalCenter
                    visible: (seg.showLabel || seg.labelReveal > 0) && seg.revealedLabelWidth > 0
                    width: Math.round(seg.revealedLabelWidth * seg.labelReveal)
                    height: segLabel.implicitHeight
                    clip: true

                    StyledText {
                        id: segLabel

                        anchors.verticalCenter: parent.verticalCenter
                        width: seg.revealedLabelWidth
                        text: seg.labelText
                        font.pixelSize: Theme.fontSizeSmall
                        font.weight: Theme.fontWeightMedium
                        wrapMode: Text.NoWrap
                        elide: Text.ElideRight
                        opacity: seg.labelReveal
                        color: seg.contentColor

                        Behavior on color {
                            enabled: root.animationsActive
                            DCommon.DColorAnim {
                                duration: Theme.expressiveDurations.expressiveEffects
                                easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
                            }
                        }
                    }
                }

                Item {
                    visible: vizSlot.visible
                    width: Math.round(Theme.spacingXS * seg.labelReveal)
                    height: Theme.outlineWidth
                }

                Item {
                    id: vizSlot

                    anchors.verticalCenter: parent.verticalCenter
                    visible: seg.showLabel || seg.labelReveal > 0
                    width: Math.round(seg.vizSize * seg.labelReveal)
                    height: seg.vizSize
                    clip: true

                    AudioVisualization {
                        anchors.centerIn: parent
                        width: seg.vizSize
                        height: seg.vizSize
                        maxBarHeight: Math.max(minBarHeight, height - Theme.spacingXXS)
                        isPlaying: !seg.isHidden && (seg.showLabel || seg.labelReveal > 0) && seg.cavaActive && root.playerLive && !Theme.reduceMotion
                        idleIconName: seg.status.icon
                        opacity: seg.labelReveal
                        barColor: seg.contentColor

                        Behavior on barColor {
                            enabled: root.animationsActive
                            DCommon.DColorAnim {
                                duration: Theme.expressiveDurations.expressiveEffects
                                easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
                            }
                        }
                    }
                }

                Item {
                    visible: chevronSlot.visible
                    width: Math.round(Theme.spacingXS * seg.chevronReveal)
                    height: Theme.outlineWidth
                }

                Item {
                    id: chevronSlot

                    anchors.verticalCenter: parent.verticalCenter
                    visible: seg.isSelected || seg.chevronReveal > 0
                    width: Math.round(Theme.iconSizeSmall * seg.chevronReveal)
                    height: Theme.iconSizeSmall
                    clip: true

                    DIcon {
                        anchors.centerIn: parent
                        name: seg.sheetOpen ? "expand_less" : "expand_more"
                        size: Theme.iconSizeSmall
                        opacity: seg.chevronReveal
                        color: seg.contentColor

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

        Rectangle {
            readonly property real dotOpacity: seg.isLive ? Math.max(0, 1 - seg.labelReveal) : 0

            visible: !seg.isHidden && dotOpacity > 0 && seg.width >= Theme.iconSizeSmall
            opacity: dotOpacity
            width: root.liveDotSize
            height: root.liveDotSize
            radius: width / 2
            anchors.left: contentWrap.left
            anchors.leftMargin: Theme.iconSizeSmall - root.liveDotOverlap
            anchors.bottom: contentWrap.bottom
            anchors.bottomMargin: -Theme.spacingXXS
            color: root.player.accent
            border.width: Theme.outlineWidth
            border.color: seg.color
        }

        MouseArea {
            anchors.fill: parent
            enabled: !seg.isHidden && (seg.isMpris ? !!seg.sourceEntry?.player : !!seg.sourceEntry?.stream?.audio)
            acceptedButtons: Qt.MiddleButton | Qt.RightButton
            cursorShape: Qt.PointingHandCursor
            onPressed: root.suppressSegmentTooltip(seg.sourceKey)
            onClicked: {
                root.suppressSegmentTooltip(seg.sourceKey);
                root.player.toggleSourcePlayback(seg.sourceEntry);
            }
        }
    }
}
