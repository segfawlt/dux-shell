pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Modules.OSD
import qs.DCommon.Widgets
import "../../../Common/IslandGoodies.js" as Goodies

Item {
    id: root

    required property var systemModel
    property var controller: null
    property bool isVertical: false
    property real iconSize: 36
    property color foreground: Theme.surfaceText
    // Without its container, onSecondaryContainer only reads on the theme's own surfaces.
    readonly property color iconColor: Qt.colorEqual(root.foreground, Theme.surfaceText) ? Theme.onSecondaryContainer : root.foreground

    // Around a camera notch the mute icon takes one ear and the slider the other.
    readonly property real notchGap: root.controller?.notchGap ?? 0
    readonly property bool ears: !root.isVertical && root.notchGap > 0
    readonly property real earLength: Math.max(0, (root.width - root.notchGap) / 2)
    readonly property string kind: root.systemModel.kind
    readonly property real hudHeight: Goodies.compactCrossForActivity(root.kind, root.controller?.compactFaceThickness ?? Theme.barHeight, root.isVertical, root.controller?.dotMode ?? false, root.controller?.volumeReplaceStyle, root.controller?.embedded ?? false)
    readonly property bool compactInline: Goodies.usesInlineSystemLevel(root.kind, root.hudHeight, Theme.buttonHeightS + Theme.spacingXS, root.isVertical, root.notchGap, root.controller?.volumeReplaceStyle)

    function pushSplit() {
        root.controller?.setFaceSplit(root.kind, root.ears ? 0 : NaN);
    }

    onEarsChanged: root.pushSplit()
    onKindChanged: {
        root._wheelAccumulator = 0;
        root.pushSplit();
    }
    Component.onCompleted: root.pushSplit()

    readonly property int maximum: Math.max(root.systemModel.minimum + 1, Math.round(root.systemModel.maximum))
    readonly property real fillRatio: Math.max(0, Math.min(1, (root.systemModel.value - root.systemModel.minimum) / Math.max(1, root.maximum - root.systemModel.minimum)))
    // DSlider's own metrics, transposed, so the two orientations read as the same control.
    readonly property real trackThickness: 12
    readonly property real handleThickness: 4
    readonly property real handleBreadth: 20
    readonly property real fillHandleGap: 3
    property real _wheelAccumulator: 0

    function trackFraction(localY) {
        if (track.travel <= 0)
            return 0;
        return 1 - (localY - root.handleThickness / 2) / track.travel;
    }

    function applyFraction(fraction) {
        const clamped = Math.max(0, Math.min(1, fraction));
        const level = root.systemModel.minimum + clamped * (root.maximum - root.systemModel.minimum);
        root.systemModel.setRatio(level / Math.max(1, root.maximum));
    }

    function applyPointerX(localX) {
        const raw = localX / Math.max(1, levelTrack.width);
        root.applyFraction(I18n.isRtl ? 1 - raw : raw);
    }

    function handleLevelWheel(wheel) {
        if (!root.systemModel.available) {
            wheel.accepted = false;
            return;
        }
        const delta = wheel.angleDelta.y || wheel.angleDelta.x;
        let direction = 0;
        if (Math.abs(delta) >= 120 && Math.abs(delta) % 120 === 0) {
            direction = delta > 0 ? 1 : -1;
        } else {
            root._wheelAccumulator += delta;
            if (Math.abs(root._wheelAccumulator) >= 100) {
                direction = root._wheelAccumulator > 0 ? 1 : -1;
                root._wheelAccumulator = 0;
            }
        }
        if (direction !== 0)
            root.systemModel.step(direction);
        wheel.accepted = true;
    }

    OsdIcon {
        readonly property real inset: Theme.spacingS - Theme.spacingXXS

        x: I18n.isRtl ? root.width - width - inset : inset
        anchors.verticalCenter: parent.verticalCenter
        visible: root.ears
        width: Theme.iconSize
        height: width
        iconName: root.systemModel.iconName
        tonal: false
        iconColor: root.iconColor
        interactive: root.systemModel.mutable
        available: root.systemModel.available
        label: root.systemModel.muted ? I18n.tr("Unmute") : I18n.tr("Mute")
        onClicked: root.systemModel.toggleMute()
    }

    OsdLevelRow {
        // The level glyph carries side bearing; give its side less room so the ends look even. The row mirrors this in RTL.
        x: I18n.isRtl ? 0 : root.earLength + root.notchGap
        width: root.earLength
        height: parent.height
        visible: !root.isVertical && root.ears
        showIcon: false
        iconColor: root.iconColor
        textColor: root.foreground
        iconName: root.systemModel.iconName
        tonalIcon: false
        iconInteractive: root.systemModel.mutable
        iconLabel: root.systemModel.muted ? I18n.tr("Unmute") : I18n.tr("Mute")
        value: Math.round(root.systemModel.value)
        minimum: root.systemModel.minimum
        maximum: root.maximum
        unit: root.systemModel.unit
        displayText: root.systemModel.displayValue
        sliderEnabled: root.systemModel.available
        onIconClicked: root.systemModel.toggleMute()
        onSliderValueChanged: newValue => root.systemModel.setRatio(newValue / Math.max(1, root.maximum))
    }

    Item {
        id: hudFace

        LayoutMirroring.enabled: I18n.isRtl
        LayoutMirroring.childrenInherit: true
        anchors.fill: parent
        anchors.leftMargin: Theme.spacingM
        anchors.rightMargin: Theme.spacingM
        visible: !root.isVertical && !root.ears

        IslandSlotHoverArea {
            anchors.fill: parent
            anchors.leftMargin: -Theme.spacingM
            anchors.rightMargin: -Theme.spacingM
            controller: root.controller
            enabled: root.controller !== null
            acceptedButtons: Qt.LeftButton | Qt.MiddleButton
            onClicked: event => {
                if (event.button === Qt.MiddleButton) {
                    if (root.systemModel.mutable)
                        root.systemModel.toggleMute();
                    return;
                }
                if ((event.modifiers & Qt.ShiftModifier) && root.systemModel.controlCenterSection !== "") {
                    root.controller?.requestControlCenter(root.systemModel.controlCenterSection, false);
                    return;
                }
                if (!root.controller?.requestExpand(true))
                    root.controller?.requestCollapse();
            }
            onWheel: wheel => root.handleLevelWheel(wheel)
        }

        Rectangle {
            id: levelBadge

            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            width: root.compactInline ? Math.max(Theme.iconSizeSmall, Math.min(Theme.buttonHeightXS, hudFace.height - Theme.spacingXS * 2)) : Math.max(Theme.buttonHeightXXS, Math.min(Theme.buttonHeightS, hudFace.height - Theme.spacingS * 2))
            height: width
            radius: width / 2
            color: root.systemModel.muted ? Theme.errorContainer : Theme.withAlpha(Theme.primaryContainer, 0.85)
            border.width: Theme.dividerWidth
            border.color: root.systemModel.muted ? Theme.withAlpha(Theme.error, 0.45) : Theme.outlineVariant

            DIcon {
                anchors.centerIn: parent
                name: root.systemModel.iconName
                size: Theme.iconSizeSmall
                color: root.systemModel.muted ? Theme.onErrorContainer : Theme.onPrimaryContainer
            }

            MouseArea {
                anchors.fill: parent
                enabled: root.systemModel.mutable
                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                Accessible.role: Accessible.Button
                Accessible.name: root.systemModel.muted ? I18n.tr("Unmute") : I18n.tr("Mute")
                onClicked: root.systemModel.toggleMute()
            }
        }

        Item {
            id: inlineRow

            visible: root.compactInline
            anchors.left: levelBadge.right
            anchors.leftMargin: Theme.spacingS
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            height: parent.height

            NumericText {
                id: inlineValue

                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: root.systemModel.displayValue.length > 0 ? root.systemModel.displayValue : (Math.round(root.systemModel.value) + root.systemModel.unit)
                color: root.systemModel.muted ? Theme.error : Theme.withAlpha(root.foreground, Theme.surfaceTextSecondary.a)
                font.pixelSize: Theme.fontSizeSmall
                font.weight: Theme.fontWeightMedium
            }

            Item {
                id: inlineTrack

                anchors.left: parent.left
                anchors.right: inlineValue.left
                anchors.rightMargin: Theme.spacingS
                anchors.verticalCenter: parent.verticalCenter
                height: Theme.spacingS

                Rectangle {
                    anchors.fill: parent
                    radius: height / 2
                    color: Theme.withAlpha(root.foreground, 0.16)

                    Rectangle {
                        anchors.left: parent.left
                        height: parent.height
                        width: parent.width * (root.systemModel.muted ? 0 : root.fillRatio)
                        radius: parent.radius
                        color: root.systemModel.available ? (root.systemModel.muted ? Theme.withAlpha(root.foreground, 0.35) : Theme.primary) : Theme.withAlpha(root.foreground, 0.18)

                        Behavior on width {
                            enabled: !inlineTrackArea.pressed && !Theme.reduceMotion
                            NumberAnimation {
                                duration: Theme.expressiveDurations.expressiveFastEffects
                                easing.type: Easing.OutCubic
                            }
                        }
                    }
                }

                MouseArea {
                    id: inlineTrackArea

                    anchors.fill: parent
                    anchors.topMargin: -Theme.spacingS
                    anchors.bottomMargin: -Theme.spacingS
                    enabled: root.systemModel.available
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onPressed: mouse => root.applyFraction(I18n.isRtl ? 1 - mouse.x / Math.max(1, inlineTrack.width) : mouse.x / Math.max(1, inlineTrack.width))
                    onPositionChanged: mouse => {
                        if (pressed)
                            root.applyFraction(I18n.isRtl ? 1 - mouse.x / Math.max(1, inlineTrack.width) : mouse.x / Math.max(1, inlineTrack.width));
                    }
                    onWheel: wheel => root.handleLevelWheel(wheel)
                }
            }
        }

        Column {
            visible: !root.compactInline
            anchors.left: levelBadge.right
            anchors.leftMargin: Theme.spacingS
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.spacingXS

            Item {
                width: parent.width
                height: Math.max(hudTitle.implicitHeight, hudValue.implicitHeight)

                StyledText {
                    id: hudTitle

                    anchors.left: parent.left
                    anchors.right: hudValue.left
                    anchors.rightMargin: Theme.spacingS
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.systemModel.title
                    color: root.foreground
                    font.pixelSize: Theme.fontSizeSmall
                    font.weight: Theme.fontWeightMedium
                    elide: Text.ElideRight
                }

                NumericText {
                    id: hudValue

                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.systemModel.displayValue.length > 0 ? root.systemModel.displayValue : (Math.round(root.systemModel.value) + root.systemModel.unit)
                    color: root.systemModel.muted ? Theme.error : Theme.withAlpha(root.foreground, Theme.surfaceTextSecondary.a)
                    font.pixelSize: Theme.fontSizeSmall
                    font.weight: Theme.fontWeightMedium
                }
            }

            Item {
                id: levelTrack

                width: parent.width
                height: Theme.spacingS

                Rectangle {
                    anchors.fill: parent
                    radius: height / 2
                    color: Theme.withAlpha(root.foreground, 0.16)

                    Rectangle {
                        anchors.left: parent.left
                        height: parent.height
                        width: parent.width * (root.systemModel.muted ? 0 : root.fillRatio)
                        radius: parent.radius
                        color: root.systemModel.available ? (root.systemModel.muted ? Theme.withAlpha(root.foreground, 0.35) : Theme.primary) : Theme.withAlpha(root.foreground, 0.18)

                        Behavior on width {
                            enabled: !levelTrackArea.pressed && !Theme.reduceMotion
                            NumberAnimation {
                                duration: Theme.expressiveDurations.expressiveFastEffects
                                easing.type: Easing.OutCubic
                            }
                        }
                    }
                }

                MouseArea {
                    id: levelTrackArea

                    anchors.fill: parent
                    anchors.topMargin: -Theme.spacingS
                    anchors.bottomMargin: -Theme.spacingS
                    enabled: root.systemModel.available
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onPressed: mouse => root.applyPointerX(mouse.x)
                    onPositionChanged: mouse => {
                        if (pressed)
                            root.applyPointerX(mouse.x);
                    }
                    onWheel: wheel => root.handleLevelWheel(wheel)
                }
            }
        }
    }

    // DSlider is horizontal only, so a side strip gets its own stacked track.
    Item {
        id: verticalFace

        anchors.fill: parent
        anchors.topMargin: Theme.spacingS
        anchors.bottomMargin: Theme.spacingS
        visible: root.isVertical

        DIcon {
            id: levelIcon

            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            name: root.systemModel.iconName
            size: Math.min(Theme.iconSize, root.iconSize)
            color: root.systemModel.mutable ? root.foreground : Theme.primary

            MouseArea {
                anchors.fill: parent
                enabled: root.systemModel.mutable
                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: root.systemModel.toggleMute()
            }
        }

        StyledText {
            id: levelLabel

            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            text: root.systemModel.displayValue.length > 0 ? root.systemModel.displayValue : (Math.round(root.systemModel.value) + root.systemModel.unit)
            color: root.foreground
            font.pixelSize: Theme.fontSizeSmall
            font.weight: Theme.fontWeightMedium
        }

        Item {
            id: track

            readonly property real travel: Math.max(0, height - root.handleThickness)
            readonly property real handleOffset: track.travel * root.fillRatio

            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: levelIcon.bottom
            anchors.topMargin: Theme.spacingS
            anchors.bottom: levelLabel.top
            anchors.bottomMargin: Theme.spacingS
            width: root.handleBreadth

            Rectangle {
                id: groove

                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: root.trackThickness
                radius: Theme.cornerRadius
                color: Theme.withAlpha(Theme.outline, Theme.foregroundAlpha)

                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: Math.max(0, Math.min(parent.height, track.handleOffset - root.fillHandleGap))
                    radius: Theme.cornerRadius
                    topLeftRadius: 0
                    topRightRadius: 0
                    color: root.systemModel.available ? Theme.primary : Theme.withAlpha(root.foreground, 0.12)
                }
            }

            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                y: track.travel - track.handleOffset
                width: root.handleBreadth
                height: root.handleThickness
                radius: Theme.cornerRadius
                color: root.systemModel.available ? Theme.primary : Theme.withAlpha(root.foreground, 0.12)
            }

            MouseArea {
                id: trackArea

                readonly property real grabPad: Theme.spacingS

                anchors.fill: parent
                anchors.margins: -grabPad
                enabled: root.systemModel.available
                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                onPressed: mouse => root.applyFraction(root.trackFraction(mouse.y - grabPad))
                onPositionChanged: mouse => {
                    if (pressed)
                        root.applyFraction(root.trackFraction(mouse.y - grabPad));
                }
            }
        }
    }
}
