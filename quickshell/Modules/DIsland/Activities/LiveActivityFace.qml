pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Window
import Quickshell.Widgets
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Widgets
import "../../../Common/IslandGoodies.js" as Goodies

Item {
    id: root

    required property var controller
    required property var activity
    property bool expanded: false
    property bool stable: false
    property bool trackSize: true
    readonly property bool vertical: controller.isVertical && !expanded
    property color foreground: Theme.surfaceText
    readonly property string iconAnimation: root.controller.liveIconAnimationMode === "activity" ? (root.activity?.iconAnimation ?? "") : root.controller.liveIconAnimationMode
    readonly property real animationIntensity: Math.max(0.1, Math.min(1, root.controller.liveIconAnimationIntensity / 100))
    property string animatedActivityKey: ""
    readonly property bool iconOnly: !expanded && (vertical || (stable ? activity?.stableCompact : activity?.compact) === "icon")
    readonly property bool hasProgress: Number.isFinite(root.activity?.progress) && root.activity.progress >= 0
    readonly property bool inlineProgressBar: !root.expanded && !root.iconOnly && root.hasProgress && root.activity?.source === "volumepeek-bar"
    readonly property bool hasProgressRing: !root.expanded && root.hasProgress && !root.inlineProgressBar
    readonly property bool recordingDotShown: !root.expanded && root.activity?.source === "recording"
    readonly property bool isScreenshot: root.activity?.source === "screenshot"
    readonly property var screenshotMeta: root.isScreenshot ? IslandBuiltinService.screenshotInfo(root.activity?.id ?? "") : null
    readonly property var compactAction: {
        if (root.expanded || root.stable || root.iconOnly || root.customFace || root.isScreenshot)
            return null;
        const actions = root.activity?.actions ?? [];
        return actions.find(action => action && action.enabled !== false && !action.pending && action.id && action.label) ?? null;
    }
    readonly property bool compactActionShown: root.compactAction !== null
    readonly property real compactCrossBudget: root.stable ? Math.max(Theme.iconSizeSmall, root.controller.compactFaceThickness - (root.controller.detachedPodsEnabled ? 0 : Theme.spacingXXS * 2)) : Goodies.compactCrossForActivity("live", root.controller.compactFaceThickness, root.controller.isVertical, root.controller.dotMode, undefined, root.controller.embedded)
    readonly property bool compactSubtitleShown: root.expanded || (!root.stable && !root.controller.embedded && root.compactCrossBudget >= Theme.fontSizeSmall * 2 + Theme.spacingM)
    readonly property real compactInset: root.stable ? (root.compactCrossBudget < Theme.buttonHeightS ? Theme.spacingXS + Theme.spacingXXS : Theme.spacingS) : (root.controller.embedded ? Theme.spacingS + Theme.spacingXXS : (root.compactSubtitleShown ? Theme.spacingM + Theme.spacingXXS : Theme.spacingM))
    readonly property bool hasLeadingContainer: !root.expanded && (root.hasProgressRing || !!root.activity?.image || !root.stable || root.recordingDotShown)
    readonly property real preferredLeadingExtent: root.expanded ? Theme.iconSizeLarge : (root.stable ? root.controller.compactIconSize : Math.max(root.controller.compactIconSize, Theme.buttonHeightXS))
    readonly property real compactLeadingExtent: root.expanded || root.vertical ? root.preferredLeadingExtent : Math.max(Theme.iconSizeSmall - Theme.spacingXXS, Math.min(root.preferredLeadingExtent, root.compactCrossBudget - Theme.spacingXS * 2))
    readonly property real compactLeadingWidth: root.isScreenshot && !root.expanded && !root.iconOnly ? Math.round(root.compactLeadingExtent * 1.38) : root.compactLeadingExtent
    readonly property real compactActionHeight: Math.max(Theme.iconSizeSmall, Math.min(Theme.buttonHeightXS, root.compactCrossBudget - Theme.spacingXS * 2))
    readonly property real compactActionWidth: root.compactActionShown ? Math.max(root.compactActionHeight, Math.ceil(compactActionMetrics.width) + (root.compactCrossBudget < Theme.buttonHeightS ? Theme.spacingS * 2 + Theme.spacingXXS : Theme.spacingM * 2)) : 0
    readonly property real inlineBarTrackLength: root.compactCrossBudget < Theme.buttonHeightXS + Theme.spacingXS ? Theme.iconSize + Theme.spacingXS : Theme.iconSizeLarge + Theme.spacingM
    readonly property real measuredLength: customFace ? (customLoader.item?.implicitWidth || controller.mediaCompactMaxLength) : iconOnly ? controller.compactFaceThickness : Math.ceil(root.compactInset * 2 + root.compactLeadingWidth + (inlineProgressBar ? Theme.spacingS + inlineBarTrackLength : 0) + Theme.spacingS + Math.max(Math.ceil(titleMetrics.width), root.compactSubtitleShown ? Math.ceil(subtitleMetrics.width) : 0) + (compactActionShown ? Theme.spacingS + compactActionWidth : 0) + Theme.spacingXS)
    readonly property real expandedWidth: customFace ? (customLoader.item?.implicitWidth || controller.mediaCompactMaxLength) : controller.mediaCompactMaxLength
    readonly property real expandedHeight: customFace ? (customLoader.item?.implicitHeight || controller.compactFaceThickness + Theme.spacingL * 2) : content.implicitHeight + Theme.spacingL * 2
    onExpandedWidthChanged: {
        if (trackSize && expanded)
            controller.liveExpandedWidth = expandedWidth;
    }
    onExpandedHeightChanged: {
        if (trackSize && expanded)
            controller.liveExpandedHeight = expandedHeight;
    }
    onMeasuredLengthChanged: {
        if (trackSize && !expanded)
            controller.liveContentLength = measuredLength;
    }
    Component.onCompleted: {
        syncActivityAnimation();
        if (trackSize && expanded) {
            controller.liveExpandedWidth = expandedWidth;
            controller.liveExpandedHeight = expandedHeight;
        }
        if (trackSize && !expanded)
            controller.liveContentLength = measuredLength;
    }
    Component.onDestruction: {
        if (ssDragHost.dragPassthrough)
            root.controller.setDragPassthrough("liveCompactScreenshot", false);
    }

    function startScreenshotDrag() {
        const fileUri = root.screenshotMeta?.fileUri ?? "";
        if (!fileUri || ssDragLauncher.dragging)
            return;
        ssDragGhost.imageSource = fileUri;
        ssDragLauncher.launch(ssDragHost, ssDragGhost, {
            "text/uri-list": fileUri + "\r\n",
            "x-special/gnome-copied-files": "copy\n" + fileUri + "\n"
        }, Qt.point(ssDragGhost.width / 2, ssDragGhost.height / 2), () => {
            ssDragGhost.imageSource = "";
            return false;
        });
    }

    QtObject {
        id: ssDragHost

        property bool dragPassthrough: false
        onDragPassthroughChanged: root.controller.setDragPassthrough("liveCompactScreenshot", dragPassthrough)
    }

    DDragLauncher {
        id: ssDragLauncher

        width: 1
        height: 1
        visible: true
        opacity: 0
        supportedActions: Qt.CopyAction
    }

    Rectangle {
        id: ssDragGhost

        property string imageSource: ""

        x: -9999
        y: -9999
        visible: true
        width: Theme.buttonHeightM + Theme.spacingL
        height: Theme.buttonHeightM + Theme.spacingL
        radius: Theme.cornerRadiusM
        color: Theme.chipSurface
        border.width: Theme.outlineWidth
        border.color: Theme.primary
        clip: true

        Image {
            anchors.fill: parent
            anchors.margins: Theme.spacingXS
            visible: ssDragGhost.imageSource !== ""
            source: ssDragGhost.imageSource
            sourceSize.width: ssDragGhost.width
            sourceSize.height: ssDragGhost.height
            cache: false
            fillMode: Image.PreserveAspectCrop
            asynchronous: false
            smooth: true
        }
    }

    StyledTextMetrics {
        id: titleMetrics
        font.pixelSize: Theme.fontSizeSmall
        font.weight: Theme.fontWeightMedium
        font.features: root.activity?.source === "timer" || root.activity?.source === "recording" || String(root.activity?.source ?? "").startsWith("volumepeek-") ? ({
                "tnum": 1
            }) : ({})
        text: root.activity?.title ?? ""
    }
    StyledTextMetrics {
        id: subtitleMetrics
        font.pixelSize: Theme.fontSizeSmall
        text: root.activity?.subtitle ?? ""
    }
    StyledTextMetrics {
        id: compactActionMetrics
        font.pixelSize: Theme.fontSizeSmall
        font.weight: Theme.fontWeightMedium
        text: root.compactAction?.label ?? ""
    }
    readonly property var renderer: IslandActivityService.renderers[activity?.source]
    readonly property Component customFace: (expanded ? renderer?.expanded : iconOnly ? null : renderer?.compact) ?? null
    readonly property Component customIcon: renderer?.icon ?? null
    readonly property bool live: visible && opacity > 0 && !!Window.window && Window.window.visible
    readonly property bool rendererMotionEnabled: live && !Theme.reduceMotion && controller.liveIconAnimationMode !== "none"
    readonly property bool motionEnabled: rendererMotionEnabled && !customFace && !customIcon

    function focusFace() {
        if (!expanded || !visible)
            return false;
        let target = customLoader.item;
        for (let i = 0; !target && i < actionRepeater.count; i++) {
            const button = actionRepeater.itemAt(i);
            if (button?.enabled)
                target = button;
        }
        target = target ?? dismissButton;
        if (typeof target.focusFace === "function")
            return target.focusFace() === true;
        target.forceActiveFocus(Qt.TabFocusReason);
        return true;
    }

    function syncActivityAnimation() {
        const key = `${root.activity?.source ?? ""}:${root.activity?.id ?? ""}:${root.iconAnimation}`;
        if (!key || key === animatedActivityKey)
            return;
        animatedActivityKey = key;
        if (iconAnimation === "wiggle" && motionEnabled && !customIcon && !activity?.image)
            wiggleAnimation.restart();
    }

    onMotionEnabledChanged: {
        if (motionEnabled)
            return;
        wiggleAnimation.stop();
        iconGlyph.rotation = 0;
        iconGlyph.scale = 1;
    }
    onActivityChanged: syncActivityAnimation()
    onIconAnimationChanged: syncActivityAnimation()
    Loader {
        id: customLoader
        anchors.fill: parent
        active: !!root.customFace
        sourceComponent: root.customFace
        // Custom Components bind to these through the Loader that hosts them.
        readonly property var activity: root.activity
        readonly property var controller: root.controller
        readonly property bool expanded: root.expanded
        readonly property bool stable: root.stable
        readonly property color foreground: root.foreground
        readonly property bool live: root.live
        readonly property bool motionEnabled: root.rendererMotionEnabled
        readonly property int motionDuration: root.controller.liveIconAnimationDuration
        readonly property real motionIntensity: root.animationIntensity
        readonly property real contentInset: root.expanded ? Theme.spacingL : root.compactInset
        readonly property real contentSpacing: Theme.spacingM
        readonly property real actionHeight: Theme.buttonHeightS
        function close() {
            root.controller.requestCollapse();
        }
    }

    IslandActivityLayout {
        id: content
        visible: !root.customFace
        anchors.centerIn: parent
        // Glyphs carry side bearing, so the icon side looks wider; nudge toward it.
        anchors.horizontalCenterOffset: root.iconOnly || root.expanded || root.hasLeadingContainer ? 0 : -Theme.spacingXXS / 2
        contentInset: root.expanded ? Theme.spacingL : root.compactInset
        width: root.iconOnly ? root.controller.compactIconSize : availableWidth

        Row {
            width: parent.width
            spacing: root.expanded ? Theme.spacingM : Theme.spacingS

            Item {
                anchors.verticalCenter: parent.verticalCenter
                width: root.compactLeadingWidth
                height: root.compactLeadingExtent
                readonly property real innerIconExtent: root.hasProgressRing ? Math.max(10, Math.round(progressRing.innerSize - 2)) : (root.expanded ? Theme.iconSizeLarge : (root.stable ? Math.min(root.controller.compactIconSize, Math.max(Theme.iconSizeSmall, root.compactLeadingExtent - Theme.spacingXS)) : Math.round(root.compactLeadingExtent * 0.56)))

                Rectangle {
                    anchors.fill: parent
                    visible: !root.expanded && !root.hasProgressRing && (!root.stable || root.recordingDotShown) && !(root.isScreenshot && !root.iconOnly)
                    radius: Math.min(width, height) / 2
                    color: root.recordingDotShown ? Theme.withAlpha(Theme.errorContainer, 0.85) : Theme.withAlpha(root.foreground, 0.1)
                    border.width: Theme.dividerWidth
                    border.color: root.recordingDotShown ? Theme.withAlpha(Theme.error, 0.45) : Theme.withAlpha(root.foreground, 0.18)
                }

                Rectangle {
                    id: recordingDot
                    anchors.centerIn: parent
                    visible: root.recordingDotShown && !root.hasProgressRing && !root.activity?.image
                    width: Math.max(Theme.spacingS, Math.round(root.compactLeadingExtent * 0.36))
                    height: width
                    radius: width / 2
                    color: Theme.error

                    SequentialAnimation {
                        loops: Animation.Infinite
                        running: root.live && recordingDot.visible && !Theme.reduceMotion
                        onRunningChanged: {
                            if (!running)
                                recordingDot.opacity = 1;
                        }
                        NumberAnimation {
                            target: recordingDot
                            property: "opacity"
                            to: 0.35
                            duration: 700
                            easing.type: Easing.InOutSine
                        }
                        NumberAnimation {
                            target: recordingDot
                            property: "opacity"
                            to: 1
                            duration: 700
                            easing.type: Easing.InOutSine
                        }
                    }
                }

                DRingGauge {
                    id: progressRing
                    anchors.fill: parent
                    visible: root.hasProgressRing
                    value: root.hasProgressRing ? root.activity.progress : -1
                    strokeWidth: Math.max(2, Math.round(Theme.spacingXXS * 0.75))
                    ringColor: root.foreground
                    trackColor: Theme.withAlpha(root.foreground, 0.22)
                }

                ClippingRectangle {
                    anchors.fill: parent
                    visible: root.isScreenshot && !root.expanded && !root.iconOnly && !!(root.activity?.image)
                    radius: Theme.cornerRadiusS
                    color: Theme.chipSurface

                    Image {
                        anchors.fill: parent
                        source: root.live && root.isScreenshot ? (root.activity?.image ?? "") : ""
                        cache: false
                        asynchronous: true
                        fillMode: Image.PreserveAspectCrop
                        sourceSize: Qt.size(Math.ceil(width * 2), Math.ceil(height * 2))
                    }
                }

                DCircularImage {
                    anchors.centerIn: parent
                    width: parent.innerIconExtent
                    height: width
                    visible: !!(root.activity?.image) && !(root.isScreenshot && !root.expanded && !root.iconOnly)
                    imageSource: root.live ? (root.activity?.image ?? "") : ""
                    fallbackIcon: "material:" + (root.activity?.icon ?? "notifications")
                    fallbackText: ""
                }

                DIcon {
                    id: iconGlyph
                    anchors.centerIn: parent
                    visible: !root.activity?.image && !root.customIcon && !recordingDot.visible
                    name: root.activity?.icon ?? "notifications"
                    size: root.expanded ? Theme.iconSizeMedium : parent.innerIconExtent
                    color: root.foreground
                    filled: true
                }

                Loader {
                    anchors.centerIn: parent
                    width: parent.innerIconExtent
                    height: width
                    active: !!root.customIcon && !root.customFace && !root.activity?.image
                    sourceComponent: root.customIcon
                    readonly property var activity: root.activity
                    readonly property var controller: root.controller
                    readonly property bool expanded: root.expanded
                    readonly property bool stable: root.stable
                    readonly property color foreground: root.foreground
                    readonly property real iconSize: root.expanded ? Theme.iconSize : parent.innerIconExtent
                    readonly property bool live: root.live && !root.customFace && !root.activity?.image
                    readonly property bool motionEnabled: live && root.rendererMotionEnabled
                    readonly property int motionDuration: root.controller.liveIconAnimationDuration
                    readonly property real motionIntensity: root.animationIntensity
                }

                SequentialAnimation {
                    id: wiggleAnimation
                    running: false
                    loops: 1
                    NumberAnimation {
                        target: iconGlyph
                        property: "rotation"
                        from: 0
                        to: -3.5 * root.animationIntensity
                        duration: Math.max(90, root.controller.liveIconAnimationDuration * 0.22)
                        easing.type: Easing.OutCubic
                    }
                    NumberAnimation {
                        target: iconGlyph
                        property: "rotation"
                        to: 3.5 * root.animationIntensity
                        duration: Math.max(130, root.controller.liveIconAnimationDuration * 0.32)
                        easing.type: Easing.InOutSine
                    }
                    NumberAnimation {
                        target: iconGlyph
                        property: "rotation"
                        to: 0
                        duration: Math.max(110, root.controller.liveIconAnimationDuration * 0.26)
                        easing.type: Easing.OutCubic
                    }
                }

                NumberAnimation {
                    target: iconGlyph
                    property: "rotation"
                    from: 0
                    to: 360
                    duration: Math.max(1000, root.controller.liveIconAnimationDuration)
                    easing.type: Easing.Linear
                    loops: Animation.Infinite
                    running: root.motionEnabled && iconGlyph.visible && root.iconAnimation === "spin"
                    onRunningChanged: {
                        if (!running)
                            iconGlyph.rotation = 0;
                    }
                }

                SequentialAnimation {
                    loops: Animation.Infinite
                    running: root.motionEnabled && iconGlyph.visible && root.iconAnimation === "pulse"
                    onRunningChanged: {
                        if (!running)
                            iconGlyph.scale = 1;
                    }
                    NumberAnimation {
                        target: iconGlyph
                        property: "scale"
                        to: 1 + 0.05 * root.animationIntensity
                        duration: Math.max(650, root.controller.liveIconAnimationDuration)
                        easing.type: Easing.InOutSine
                    }
                    NumberAnimation {
                        target: iconGlyph
                        property: "scale"
                        to: 1
                        duration: Math.max(650, root.controller.liveIconAnimationDuration)
                        easing.type: Easing.InOutSine
                    }
                    PauseAnimation {
                        duration: 1100
                    }
                }
            }

            Rectangle {
                id: inlineTrack
                visible: root.inlineProgressBar
                anchors.verticalCenter: parent.verticalCenter
                width: root.inlineBarTrackLength
                height: Theme.spacingXS
                radius: height / 2
                color: Theme.withAlpha(root.foreground, 0.22)

                Rectangle {
                    width: parent.width * Math.max(0, Math.min(1, root.activity?.progress ?? 0))
                    height: parent.height
                    radius: parent.radius
                    color: root.foreground

                    Behavior on width {
                        enabled: !Theme.reduceMotion
                        NumberAnimation {
                            duration: Theme.expressiveDurations.expressiveFastEffects
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: Theme.expressiveCurves.expressiveFastEffects
                        }
                    }
                }
            }

            Column {
                width: Math.max(0, parent.width - root.compactLeadingWidth - parent.spacing - (root.inlineProgressBar ? inlineTrack.width + parent.spacing : 0) - (root.compactActionShown ? compactActionButton.width + parent.spacing : 0) - (root.expanded ? dismissButton.width + parent.spacing : 0))
                anchors.verticalCenter: parent.verticalCenter
                visible: !root.iconOnly
                spacing: root.expanded ? Theme.spacingXXS : 0

                StyledText {
                    width: parent.width
                    text: root.activity?.title ?? ""
                    textFormat: Text.PlainText
                    color: root.foreground
                    font.pixelSize: root.expanded ? Theme.fontSizeMedium : Theme.fontSizeSmall
                    font.weight: Theme.fontWeightMedium
                    font.features: root.activity?.source === "timer" || root.activity?.source === "recording" || String(root.activity?.source ?? "").startsWith("volumepeek-") ? ({
                            "tnum": 1
                        }) : ({})
                    wrapMode: Text.NoWrap
                    elide: Text.ElideRight
                }

                StyledText {
                    width: parent.width
                    visible: !!text && root.compactSubtitleShown
                    text: root.activity?.subtitle ?? ""
                    textFormat: Text.PlainText
                    color: root.foreground
                    opacity: 0.75
                    font.pixelSize: Theme.fontSizeSmall
                    wrapMode: Text.NoWrap
                    elide: Text.ElideRight
                }
            }

            StyledButton {
                id: compactActionButton
                visible: root.compactActionShown
                anchors.verticalCenter: parent.verticalCenter
                width: root.compactActionWidth
                height: root.compactActionHeight
                padding: 0
                radius: height / 2
                color: {
                    const isPrimary = root.compactAction?.role === "primary";
                    if (isPrimary)
                        return hovered || pressed ? Theme.blend(Theme.primary, Theme.onPrimary, 0.14) : Theme.primary;
                    return hovered || pressed ? Theme.withAlpha(root.foreground, Theme.surfaceTextHover.a) : Theme.withAlpha(root.foreground, 0.12);
                }
                border.width: root.compactAction?.role === "primary" ? 0 : Theme.dividerWidth
                border.color: Theme.withAlpha(root.foreground, 0.22)
                onPressed: root.controller.hoverOpenTimer.stop()
                onClicked: {
                    if (root.compactAction)
                        IslandActivityService.invoke(root.activity.source, root.activity.id, root.compactAction.id);
                }

                contentItem: StyledText {
                    text: root.compactAction?.label ?? ""
                    textFormat: Text.PlainText
                    color: root.compactAction?.role === "primary" ? Theme.onPrimary : root.foreground
                    font.pixelSize: Theme.fontSizeSmall
                    font.weight: Theme.fontWeightMedium
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }
            }

            DActionButton {
                id: dismissButton
                visible: root.expanded
                anchors.verticalCenter: parent.verticalCenter
                iconName: "close"
                iconColor: root.foreground
                Accessible.name: I18n.tr("Close")
                onClicked: root.controller.requestCollapse()
            }
        }

        Column {
            width: parent.width
            visible: root.expanded && (!!root.activity?.value || !!root.activity?.status)
            spacing: Theme.spacingXS

            StyledText {
                width: parent.width
                visible: !!text
                text: root.activity?.value ?? ""
                textFormat: Text.PlainText
                color: root.foreground
                font.pixelSize: Theme.fontSizeXLarge
                font.weight: Theme.fontWeightMedium
                elide: Text.ElideRight
            }

            StyledText {
                width: parent.width
                visible: !!text
                text: root.activity?.status ?? ""
                textFormat: Text.PlainText
                color: root.foreground
                opacity: 0.75
                font.pixelSize: Theme.fontSizeSmall
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
            }
        }

        StyledText {
            width: parent.width
            visible: root.expanded && !!text
            text: root.activity?.body ?? ""
            textFormat: Text.PlainText
            color: root.foreground
            font.pixelSize: Theme.fontSizeSmall
            opacity: 0.8
            wrapMode: Text.Wrap
            maximumLineCount: 4
            elide: Text.ElideRight
        }

        Rectangle {
            width: parent.width
            height: Theme.spacingXS
            radius: height / 2
            visible: root.expanded && (root.activity?.progress ?? -1) >= 0
            color: Theme.withAlpha(root.foreground, 0.2)

            Rectangle {
                width: parent.width * Math.max(0, root.activity?.progress ?? 0)
                height: parent.height
                radius: parent.radius
                color: root.foreground

                Behavior on width {
                    enabled: !Theme.reduceMotion
                    NumberAnimation {
                        duration: Math.min(220, Math.max(120, root.controller.liveIconAnimationDuration * 0.24))
                        easing.type: Easing.OutCubic
                    }
                }
            }
        }

        Flow {
            id: actionRow
            width: parent.width
            visible: root.expanded && (actionRepeater.count > 0 || !!root.activity?.dismissible)
            spacing: Theme.spacingS

            Repeater {
                id: actionRepeater
                model: root.activity?.actions ?? []

                DButton {
                    required property var modelData
                    maximumWidth: actionRow.width
                    buttonHeight: Theme.buttonHeightS
                    wrapText: true
                    enabled: modelData.enabled !== false && !modelData.pending
                    busy: root.live && !!modelData.pending && root.rendererMotionEnabled
                    backgroundColor: modelData.role === "primary" ? Theme.primary : modelData.role === "destructive" ? Theme.errorContainer : Theme.withAlpha(root.foreground, 0.12)
                    textColor: modelData.role === "primary" ? Theme.onPrimary : modelData.role === "destructive" ? Theme.onErrorContainer : root.foreground
                    Accessible.description: modelData.pending ? I18n.tr("Loading") : ""
                    text: modelData.label
                    onClicked: IslandActivityService.invoke(root.activity.source, root.activity.id, modelData.id)
                }
            }

            DButton {
                visible: !!root.activity?.dismissible
                maximumWidth: actionRow.width
                buttonHeight: Theme.buttonHeightS
                wrapText: true
                backgroundColor: Theme.withAlpha(root.foreground, 0.12)
                textColor: root.foreground
                text: I18n.tr("Dismiss")
                onClicked: {
                    IslandActivityService.remove(root.activity.source, root.activity.id);
                    root.controller.requestCollapse();
                }
            }
        }
    }

    MouseArea {
        id: ssCompactMouse

        property point pressPos: Qt.point(0, 0)
        property bool dragTriggered: false

        anchors.fill: parent
        visible: root.isScreenshot && !root.expanded
        enabled: visible
        acceptedButtons: Qt.LeftButton
        cursorShape: root.screenshotMeta?.fileUri ? Qt.OpenHandCursor : Qt.PointingHandCursor
        onPressed: mouse => {
            root.controller.hoverOpenTimer.stop();
            ssCompactMouse.pressPos = Qt.point(mouse.x, mouse.y);
            ssCompactMouse.dragTriggered = false;
        }
        onPositionChanged: mouse => {
            if (!pressed || ssCompactMouse.dragTriggered || !(mouse.buttons & Qt.LeftButton))
                return;
            if (!root.screenshotMeta?.fileUri)
                return;
            const dx = mouse.x - ssCompactMouse.pressPos.x;
            const dy = mouse.y - ssCompactMouse.pressPos.y;
            if (dx * dx + dy * dy > 36) {
                ssCompactMouse.dragTriggered = true;
                root.startScreenshotDrag();
            }
        }
        onClicked: {
            if (ssCompactMouse.dragTriggered)
                return;
            root.controller.expandLiveEntry(root.activity, false);
        }
    }
}
