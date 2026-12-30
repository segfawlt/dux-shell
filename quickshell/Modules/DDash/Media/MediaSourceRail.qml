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
import "../../../DCommon/Common/FocusNavigation.js" as FocusNavigation
import "../../../DCommon/Common/WheelInput.js" as WheelInput

Item {
    id: root

    required property var player
    property bool showListeningPrefix: true

    LayoutMirroring.enabled: I18n.isRtl
    LayoutMirroring.childrenInherit: true

    readonly property var rawSources: root.player.mediaSources ?? []
    readonly property string fallbackIdentity: root.player.presentation?.identity ?? ""
    readonly property bool hasPresentation: !!root.player.presentation || fallbackIdentity !== ""
    readonly property var fallbackEntries: hasPresentation ? [{
        key: "__fallback__",
        kind: root.player.streamFocused ? "stream" : "mpris",
        isActive: true,
        held: false,
        player: root.player.activePlayer ?? null,
        stream: root.player.effectiveStream ?? null,
        baseLabel: fallbackIdentity,
        title: "",
        chipLabel: fallbackIdentity,
        appId: "",
        tooltip: fallbackIdentity
    }] : []
    readonly property var sources: rawSources.length > 0 ? rawSources : fallbackEntries
    readonly property bool hasSource: sources.length > 0
    readonly property bool multiSource: sources.length >= 2
    readonly property int activeIndex: MediaSources.activeSourceIndex(sources, root.player.activeSourceKey ?? "")
    readonly property var activeEntry: (activeIndex >= 0 && activeIndex < sources.length) ? (sources[activeIndex] ?? null) : null
    readonly property string activeKey: activeEntry?.key ?? ""
    readonly property string activeLabelText: activeEntry?.chipLabel ?? fallbackIdentity
    readonly property bool playerLive: !!root.player.live
    property int segmentRevision: 0
    property bool animationsReady: false
    property bool tearingDown: false
    readonly property bool animationsActive: root.animationsReady && root.playerLive && !Theme.reduceMotion && DashMetrics.animationsEnabled
    readonly property var spatialSpring: Theme.springPreset("defaultSpatial")
    property var hoveredSegment: null
    property string suppressedTooltipKey: ""
    property var activeTooltipSegment: null
    property int windowStart: 0

    readonly property real segmentSpacing: Theme.pillControls ? Theme.groupedListGap : Theme.spacingXS
    readonly property real compactContentWidth: Theme.iconSizeSmall
    readonly property real vizSize: Theme.iconSizeSmall - Theme.spacingXXS
    readonly property real fullSegmentWidth: Theme.iconSizeSmall + Theme.spacingS * 2
    readonly property real badgeHeight: Theme.iconSizeSmall + Theme.spacingXXS
    readonly property real badgePadH: Theme.spacingXS + Theme.spacingXXS
    readonly property real overflowPadH: Theme.spacingS
    readonly property real oneDigitOverflowWidth: overflowPadH * 2 + badgeWidthFor(oneDigitCountMeasure) + Theme.spacingXS + Theme.iconSizeSmall
    readonly property real multiDigitOverflowWidth: overflowPadH * 2 + badgeWidthFor(multiDigitCountMeasure) + Theme.spacingXS + Theme.iconSizeSmall
    readonly property real minActiveSegmentWidth: Theme.buttonHeightM * 2
    readonly property real comfortActiveSegmentWidth: minActiveSegmentWidth + Theme.spacingM * 2 + Theme.spacingXS
    readonly property real minLabeledSegmentWidth: Theme.iconSizeSmall + Theme.spacingS * 2 + Theme.spacingXS * 2 + vizSize + Theme.buttonHeightXS * 2
    readonly property real maxLabeledSegmentWidth: comfortActiveSegmentWidth
    readonly property real liveDotSize: Theme.spacingXS + Theme.spacingXXS
    readonly property real liveDotOverlap: Theme.spacingXS

    readonly property real rawPrefixWidth: Math.ceil(prefixMeasure.implicitWidth)
    readonly property real prefixCap: Math.floor(Math.max(0, root.width) * DashMetrics.mediaDeviceNameWidthRatio)
    readonly property real activeRawLabelW: Math.ceil(activeLabelMeasure.implicitWidth)
    readonly property real activeNaturalChevWidth: Theme.spacingM * 2 + compactContentWidth
        + (activeRawLabelW > 0 ? Theme.spacingXS + activeRawLabelW : 0)
        + Theme.spacingXS + vizSize
        + Theme.spacingXS + Theme.iconSizeSmall
    readonly property bool canFitPrefix: showListeningPrefix && hasSource && rawPrefixWidth > 0 && (
        !multiSource
            ? root.width >= rawPrefixWidth + Theme.spacingM + minActiveSegmentWidth
            : root.width >= rawPrefixWidth + Theme.spacingM + activeNaturalChevWidth + (sources.length - 1) * (fullSegmentWidth + segmentSpacing)
    )
    readonly property real prefixWidth: canFitPrefix ? Math.min(rawPrefixWidth, prefixCap) : 0
    readonly property real prefixBlockWidth: prefixWidth > 0 ? prefixWidth + Theme.spacingM : 0
    readonly property real availRailWidth: Math.max(0, root.width - prefixBlockWidth)
    readonly property real maxActiveSegmentWidth: multiSource
        ? Math.max(comfortActiveSegmentWidth, Math.round(availRailWidth * DashMetrics.mediaSourceActiveWidthRatio))
        : availRailWidth

    readonly property var stripMetrics: ({
        gap: segmentSpacing,
        fullWidth: fullSegmentWidth,
        oneDigitOverflowWidth: oneDigitOverflowWidth,
        multiDigitOverflowWidth: multiDigitOverflowWidth,
        minActiveWidth: minActiveSegmentWidth,
        comfortActiveWidth: comfortActiveSegmentWidth,
        minLabeledWidth: minLabeledSegmentWidth,
        maxLabeledWidth: maxLabeledSegmentWidth,
        maxActiveWidth: maxActiveSegmentWidth,
        labeledBudgetRatio: DashMetrics.mediaSourceLabeledBudgetRatio
    })
    readonly property var stripLayout: MediaSources.layoutSourceStrip(sources.length, activeIndex, availRailWidth, stripMetrics, windowStart)
    readonly property bool anyHiddenSourceLive: {
        const hidden = stripLayout.hiddenIndices ?? [];
        for (let i = 0; i < hidden.length; i++) {
            if (root.player.isSourceLive(sources[hidden[i]]))
                return true;
        }
        return false;
    }

    readonly property int visualFirstIndex: {
        if (segmentRevision < 0 || !hasSource)
            return -1;
        for (let i = 0; i < segRepeater.count; i++) {
            const slot = segRepeater.itemAt(i) as SegmentSlot;
            if (slot && slot.rawSegWidth > 0)
                return i;
        }
        return -1;
    }
    readonly property int visualLastIndex: {
        if (segmentRevision < 0 || !hasSource)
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
        if (segmentRevision < 0 || !hasSource)
            return 0;
        let sum = overflowSlot.rawSegWidth;
        for (let i = 0; i < segRepeater.count; i++) {
            const slot = segRepeater.itemAt(i) as SegmentSlot;
            if (slot)
                sum += slot.rawSlotWidth;
        }
        return sum;
    }
    readonly property real budgetScale: availRailWidth <= 0 ? 0 : (rawTotalWidth > availRailWidth ? (availRailWidth / rawTotalWidth) : 1)
    readonly property real renderedRailWidth: Math.min(availRailWidth, rawTotalWidth)
    readonly property real headerGroupWidth: prefixBlockWidth + renderedRailWidth
    readonly property real headerGroupX: showListeningPrefix
        ? Math.max(0, Math.round((root.width - headerGroupWidth) / 2))
        : (I18n.isRtl ? Math.max(0, root.width - headerGroupWidth) : 0)

    readonly property bool anySpringRunning: {
        if (segmentRevision < 0 || !hasSource)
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
        if (segmentRevision < 0 || !hasSource)
            return null;
        return segmentAt(activeIndex) ?? segmentAt(stripLayout.start) ?? segmentAt(0);
    }
    readonly property var panelButtons: overflowSlot.visible
        ? [primaryButton, overflowSeg].filter(Boolean)
        : (primaryButton ? [primaryButton] : [])
    readonly property var focusTargets: {
        if (segmentRevision < 0 || !hasSource)
            return [];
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

    implicitHeight: Theme.buttonHeightXS

    onPlayerLiveChanged: {
        if (!playerLive) {
            animationsReady = false;
            clearHoverState();
            stripTooltip.text = "";
            return;
        }
        scheduleAnimationsReady();
    }

    onHasSourceChanged: {
        syncWindowStart();
        if (!hasSource) {
            animationsReady = false;
            clearHoverState();
            stripTooltip.text = "";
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

    Component.onDestruction: {
        tearingDown = true;
        clearHoverState();
        stripTooltip.text = "";
    }

    function badgeWidthFor(measureItem) {
        return Math.max(badgeHeight, Math.ceil(measureItem.implicitWidth) + badgePadH * 2);
    }

    function scheduleAnimationsReady() {
        if (animationsReady || !playerLive || !hasSource || width <= 0)
            return;
        Qt.callLater(() => {
            if (root.playerLive && root.hasSource && root.width > 0)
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
        if (!multiSource || availRailWidth <= 0) {
            if (windowStart !== 0)
                windowStart = 0;
            return;
        }
        const next = MediaSources.layoutSourceStrip(sources.length, activeIndex, availRailWidth, stripMetrics, windowStart).start;
        if (next !== windowStart)
            windowStart = next;
    }

    function sourceStatusText(entry, isActiveCenter, precomputedStatus) {
        if (!entry)
            return "";
        const st = precomputedStatus ?? root.player.entryStatus(entry);
        const stateLabel = root.player.sourceStateLabel(st.stateKey);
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
        if (!root.playerLive || !root.hasSource)
            stripTooltip.text = "";
    }

    function presentSegmentTooltip(seg) {
        if (!seg || !seg.visible || !seg.enabled || !root.hasSource || !root.playerLive)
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
            if (!root.hasSource || !root.playerLive || seg.hoverTooltipText === "" || (key !== "" && key === root.suppressedTooltipKey)) {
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
            if (root.hasSource && root.playerLive && seg.hoverTooltipText !== "" && (key === "" || key !== root.suppressedTooltipKey)) {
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

    function scheduleHiddenFocusRestore(seg, showRing) {
        if (root.tearingDown)
            return;
        Qt.callLater(() => {
            if (root.tearingDown || !root.playerLive || root.player.panel !== "")
                return;
            const cur = Window.activeFocusItem;
            if (cur && cur !== seg && (cur instanceof TextInput || (cur.focusPolicy ?? Qt.NoFocus) !== Qt.NoFocus))
                return;
            const target = (seg && !seg.isHidden && seg.visible && seg.enabled) ? seg : root.primaryButton;
            if (!target || (target === seg && seg.isHidden) || !target.visible || !target.enabled)
                return;
            if (showRing)
                FocusNavigation.focusItem(target, false);
            else
                target.forceActiveFocus(Qt.OtherFocusReason);
        });
    }

    function handleSegmentDestroyed(seg) {
        if (root.tearingDown)
            return;
        const shouldRestore = seg.activeFocus || seg.wasActiveFocus;
        const showRing = seg.activeFocus ? seg.visualFocus : seg.wasVisualFocus;
        seg.wasActiveFocus = false;
        seg.wasVisualFocus = false;
        if (root.suppressedTooltipKey !== "" && root.suppressedTooltipKey === seg.sourceKey)
            root.suppressedTooltipKey = "";
        if (root.hoveredSegment === seg) {
            tooltipDwellTimer.stop();
            root.hoveredSegment = null;
        }
        if (root.activeTooltipSegment === seg)
            dismissStripTooltip();
        if (shouldRestore)
            root.scheduleHiddenFocusRestore(null, showRing);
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
        id: activeLabelMeasure
        visible: false
        text: root.activeLabelText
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
        text: "+" + String(Math.max(10, Math.max(0, root.sources.length - 1))).replace(/\d/g, "8")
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

        Row {
            id: segmentRow

            anchors.left: listeningCaption.visible ? listeningCaption.right : parent.left
            anchors.leftMargin: listeningCaption.visible ? Theme.spacingM : 0
            anchors.verticalCenter: parent.verticalCenter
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
                    readonly property bool liveHighlight: root.anyHiddenSourceLive && !overflowSeg.sheetOpen
                    readonly property real badgeWidth: root.stripLayout.hiddenCount < 10
                        ? root.badgeWidthFor(oneDigitCountMeasure)
                        : root.badgeWidthFor(multiDigitCountMeasure)
                    readonly property string hoverTooltipText: root.stripLayout.hiddenCount > 0
                        ? [I18n.tr("Players", "Media player selection"), "+" + root.stripLayout.hiddenCount].join(" · ")
                        : I18n.tr("Players", "Media player selection")

                    property bool wasActiveFocus: false
                    property bool wasVisualFocus: false

                    onActiveFocusChanged: {
                        if (activeFocus) {
                            wasActiveFocus = true;
                            wasVisualFocus = visualFocus;
                            return;
                        }
                        if (!isHidden && Window.activeFocusItem !== null) {
                            wasActiveFocus = false;
                            wasVisualFocus = false;
                        }
                    }

                    onIsHiddenChanged: {
                        if (!isHidden)
                            return;
                        const shouldRestore = overflowSeg.activeFocus || overflowSeg.wasActiveFocus;
                        const showRing = overflowSeg.activeFocus ? overflowSeg.visualFocus : overflowSeg.wasVisualFocus;
                        overflowSeg.wasActiveFocus = false;
                        overflowSeg.wasVisualFocus = false;
                        if (shouldRestore)
                            root.scheduleHiddenFocusRestore(overflowSeg, showRing);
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
                    onVisualFocusChanged: {
                        if (!isHidden && overflowSeg.activeFocus)
                            overflowSeg.wasVisualFocus = overflowSeg.visualFocus;
                        root.handleSegmentFocus(overflowSeg);
                    }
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

                        Row {
                            anchors.centerIn: parent
                            spacing: Theme.spacingXS

                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                visible: root.stripLayout.hiddenCount > 0
                                width: overflowSeg.badgeWidth
                                height: root.badgeHeight
                                radius: Theme.fullRadius(width, height)
                                color: overflowSeg.liveHighlight
                                    ? root.player.accent
                                    : Theme.withAlpha(overflowSeg.contentColor, Theme.tonalTintAlpha)

                                StyledText {
                                    anchors.centerIn: parent
                                    text: "+" + root.stripLayout.hiddenCount
                                    font.pixelSize: Theme.fontSizeSmall
                                    font.weight: Theme.fontWeightMedium
                                    wrapMode: Text.NoWrap
                                    color: overflowSeg.liveHighlight ? root.player.onAccent : overflowSeg.contentColor
                                }
                            }

                            DIcon {
                                anchors.verticalCenter: parent.verticalCenter
                                name: "keyboard_arrow_down"
                                size: Theme.iconSizeSmall
                                color: overflowSeg.contentColor
                                rotation: overflowSeg.sheetOpen ? 180 : 0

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
        readonly property bool showInlineChevron: isSelected && !root.stripLayout.showOverflow
        readonly property bool isMpris: sourceEntry?.kind === "mpris" && !!sourceEntry?.player
        readonly property var status: root.player.entryStatus(sourceEntry)
        readonly property bool isLive: status.live
        readonly property bool cavaActive: status.cavaActive
        readonly property bool wantsTrailingStatus: MediaSources.shouldShowTrailingStatus(status, segAppIcon.showingFallback)
        readonly property bool sheetOpen: root.player.panel === panelId && (!overflowSlot.visible || root.player.panelOpener !== overflowSeg)
        readonly property string labelText: sourceEntry?.chipLabel ?? root.fallbackIdentity
        readonly property real slotWidthCap: slotInfo?.targetWidth ?? (isSelected ? root.maxActiveSegmentWidth : root.fullSegmentWidth)
        readonly property real segPadH: isSelected ? Theme.spacingM : Theme.spacingS
        readonly property real compactContentWidth: root.compactContentWidth
        readonly property real vizSize: root.vizSize
        readonly property real chevSpace: showInlineChevron ? (Theme.spacingXS + Theme.iconSizeSmall) : 0
        readonly property real maxLabelWidth: {
            if (isSelected)
                return Math.max(0, slotWidthCap - segPadH * 2 - compactContentWidth - Theme.spacingXS - vizExtraWidth - chevSpace);
            if (isLabeled)
                return Math.max(0, slotWidthCap - segPadH * 2 - compactContentWidth - Theme.spacingXS - vizExtraWidth);
            return 0;
        }
        readonly property real revealedLabelWidth: Math.min(Math.ceil(labelMetrics.advanceWidth), maxLabelWidth)
        readonly property real labelExtraWidth: revealedLabelWidth > 0 ? (Theme.spacingXS + revealedLabelWidth) : 0
        readonly property real vizExtraWidth: wantsTrailingStatus ? (Theme.spacingXS + vizSize) : 0
        readonly property real chevronExtraWidth: Theme.spacingXS + Theme.iconSizeSmall
        readonly property string sourceKey: sourceEntry?.key ?? ""
        readonly property string hoverTooltipText: root.sourceStatusText(sourceEntry, isSelected, status)
        readonly property real targetWidth: {
            if (isHidden)
                return 0;
            if (isSelected)
                return Math.min(slotWidthCap, Math.round(compactContentWidth + labelExtraWidth + vizExtraWidth + (showInlineChevron ? chevronExtraWidth : 0) + segPadH * 2));
            if (isLabeled)
                return Math.min(slotWidthCap, Math.round(compactContentWidth + labelExtraWidth + vizExtraWidth + segPadH * 2));
            return slotInfo?.targetWidth ?? root.fullSegmentWidth;
        }
        readonly property real rawWidth: Math.max(0, Math.round(widthSpring.value))
        readonly property bool springRunning: widthSpring.running

        property real labelReveal: showLabel ? 1 : 0
        property real vizReveal: (showLabel && wantsTrailingStatus) ? 1 : 0
        property real chevronReveal: showInlineChevron ? 1 : 0
        property real lastLabelWidth: showLabel ? revealedLabelWidth : 0

        onRevealedLabelWidthChanged: {
            if (showLabel && revealedLabelWidth > 0)
                lastLabelWidth = revealedLabelWidth;
        }
        onShowLabelChanged: {
            if (showLabel && revealedLabelWidth > 0)
                lastLabelWidth = revealedLabelWidth;
        }
        onLabelRevealChanged: {
            if (!showLabel && labelReveal <= 0)
                lastLabelWidth = 0;
        }

        property bool wasActiveFocus: false
        property bool wasVisualFocus: false

        onActiveFocusChanged: {
            if (activeFocus) {
                wasActiveFocus = true;
                wasVisualFocus = visualFocus;
                return;
            }
            if (!isHidden && seg.index < root.sources.length && Window.activeFocusItem !== null) {
                wasActiveFocus = false;
                wasVisualFocus = false;
            }
        }

        onTargetWidthChanged: widthSpring.retarget(targetWidth)
        onIsHiddenChanged: {
            if (!isHidden)
                return;
            const shouldRestore = seg.activeFocus || seg.wasActiveFocus;
            const showRing = seg.activeFocus ? seg.visualFocus : seg.wasVisualFocus;
            seg.wasActiveFocus = false;
            seg.wasVisualFocus = false;
            if (shouldRestore)
                root.scheduleHiddenFocusRestore(seg, showRing);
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

        Behavior on vizReveal {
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
        selectedColor: (root.multiSource || seg.sheetOpen) ? root.player.accentContainer : root.player.accentSecondaryContainer
        selectedContentColor: (root.multiSource || seg.sheetOpen) ? root.player.onAccentContainer : root.player.onAccentSecondaryContainer
        unselectedColor: root.player.accentSecondaryContainer
        unselectedContentColor: root.player.onAccentSecondaryContainer
        focusRingColor: root.player.focusRing
        tooltipText: ""
        Accessible.role: seg.isSelected ? Accessible.Button : Accessible.RadioButton
        Accessible.name: seg.hoverTooltipText
        Accessible.checkable: true
        Accessible.checked: seg.isSelected ? seg.sheetOpen : false
        Accessible.onToggleAction: seg.click()
        onHoveredChanged: root.handleSegmentHover(seg)
        onVisualFocusChanged: {
            if (!isHidden && seg.activeFocus)
                seg.wasVisualFocus = seg.visualFocus;
            root.handleSegmentFocus(seg);
        }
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
            implicitWidth: Math.min(Math.max(0, seg.width - seg.segPadH * 2), segRow.implicitWidth)
            implicitHeight: segRow.implicitHeight

            Row {
                id: segRow

                anchors.left: parent.left
                spacing: 0
                opacity: (seg.isSelected || seg.isLive) ? 1 : DashMetrics.mutedAlpha

                Behavior on opacity {
                    enabled: root.animationsActive
                    DCommon.DAnim {
                        duration: Theme.expressiveDurations.expressiveEffects
                        easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
                    }
                }

                AppIcon {
                    id: segAppIcon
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
                    visible: segLabelSlot.visible && segLabelSlot.effectiveLabelWidth > 0
                    width: Math.round(Theme.spacingXS * seg.labelReveal)
                    height: Theme.outlineWidth
                }

                Item {
                    id: segLabelSlot

                    readonly property real effectiveLabelWidth: seg.showLabel ? seg.revealedLabelWidth : seg.lastLabelWidth

                    anchors.verticalCenter: parent.verticalCenter
                    visible: (seg.showLabel || seg.labelReveal > 0) && effectiveLabelWidth > 0
                    width: Math.round(effectiveLabelWidth * seg.labelReveal)
                    height: segLabel.implicitHeight
                    clip: true

                    StyledText {
                        id: segLabel

                        anchors.verticalCenter: parent.verticalCenter
                        width: segLabelSlot.effectiveLabelWidth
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
                    width: Math.round(Theme.spacingXS * seg.vizReveal)
                    height: Theme.outlineWidth
                }

                Item {
                    id: vizSlot

                    anchors.verticalCenter: parent.verticalCenter
                    visible: (seg.showLabel && seg.wantsTrailingStatus) || seg.vizReveal > 0
                    width: Math.round(seg.vizSize * seg.vizReveal)
                    height: seg.vizSize
                    clip: true

                    AudioVisualization {
                        anchors.centerIn: parent
                        width: seg.vizSize
                        height: seg.vizSize
                        maxBarHeight: Math.max(minBarHeight, height - Theme.spacingXXS)
                        isPlaying: seg.isSelected && !seg.isHidden && seg.cavaActive && root.playerLive && !Theme.reduceMotion
                        idleIconName: seg.status.icon
                        opacity: seg.vizReveal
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
                    visible: seg.showInlineChevron || seg.chevronReveal > 0
                    width: Math.round(Theme.iconSizeSmall * seg.chevronReveal)
                    height: Theme.iconSizeSmall
                    clip: true

                    DIcon {
                        anchors.centerIn: parent
                        name: "keyboard_arrow_down"
                        size: Theme.iconSizeSmall
                        opacity: seg.chevronReveal
                        color: seg.contentColor
                        rotation: seg.sheetOpen ? 180 : 0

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

        Rectangle {
            readonly property real dotOpacity: (!seg.isSelected && seg.isLive) ? Math.max(0, 1 - seg.labelReveal) : 0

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
            onPressed: {
                root.suppressSegmentTooltip(seg.sourceKey);
                if (Window.activeFocusItem?.visualFocus)
                    seg.forceActiveFocus(Qt.MouseFocusReason);
            }
            onClicked: {
                root.suppressSegmentTooltip(seg.sourceKey);
                root.player.toggleSourcePlayback(seg.sourceEntry);
            }
        }
    }
}
