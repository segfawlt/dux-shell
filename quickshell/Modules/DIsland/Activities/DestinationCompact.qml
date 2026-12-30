pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.DCommon.Widgets
import "../../../Common/IslandGoodies.js" as Goodies

Item {
    id: root

    required property var controller
    required property string activityId
    required property string label
    property string value: ""
    property real labelWidth: 0
    property string iconName: ""
    property color iconColor: Theme.primary
    property string badgeRole: ""
    property bool valuePill: false
    property color foreground: Theme.surfaceText
    readonly property color secondaryForeground: Theme.withAlpha(root.foreground, Theme.surfaceTextSecondary.a)
    property Component leading: null
    property Component trailing: null

    LayoutMirroring.enabled: I18n.isRtl
    LayoutMirroring.childrenInherit: true

    readonly property bool isVertical: root.controller?.isVertical ?? false
    // Around a notch the icon and text take one ear each; ears measure their items, since the row would loop.
    readonly property bool hasLeading: root.leading !== null
    readonly property bool hasIcon: root.iconName !== ""
    readonly property bool hasTrailing: root.trailing !== null
    readonly property bool hasBadge: root.hasIcon && root.badgeRole !== "" && !root.isVertical && !root.ears
    readonly property real compactCross: Goodies.compactCrossForActivity(root.activityId, root.controller?.compactFaceThickness ?? Theme.barHeight, root.isVertical, root.controller?.dotMode ?? false, undefined, root.controller?.embedded ?? false)
    readonly property bool dense: (root.controller?.embedded ?? false) || root.compactCross < Theme.buttonHeightS
    // Fixed token size so compact width never oscillates with animated pill height during morphs.
    readonly property real badgeSize: root.dense ? Math.max(Theme.iconSizeSmall, Math.min(Theme.buttonHeightXXS, root.compactCross - Theme.spacingXS * 2)) : Theme.buttonHeightXXS
    readonly property color badgeFill: {
        switch (root.badgeRole) {
        case "error":
            return Theme.errorContainer;
        case "warning":
            return Theme.blend(Theme.chipSurface, Theme.warning, 0.28);
        case "primary":
            return Theme.primaryContainer;
        case "secondary":
            return Theme.secondaryContainer;
        default:
            return Theme.withAlpha(Theme.chipSurface, 0.8);
        }
    }
    readonly property color badgeIconColor: {
        switch (root.badgeRole) {
        case "error":
            return Theme.onErrorContainer;
        case "primary":
            return Theme.onPrimaryContainer;
        case "secondary":
            return Theme.onSecondaryContainer;
        default:
            return root.iconColor;
        }
    }
    readonly property real leadLength: (root.hasLeading ? leadingSlot.width : 0) + (root.hasIcon ? (root.hasBadge ? root.badgeSize : leadIcon.width) : 0) + (root.hasLeading && root.hasIcon ? compactRow.spacing : 0)
    readonly property real trailLength: labelText.width + (root.value !== "" ? compactRow.spacing + valueSlot.width : 0) + (root.hasTrailing ? compactRow.spacing + trailingSlot.width : 0)
    readonly property bool ears: !root.isVertical && (root.controller?.notchGap ?? 0) > 0 && ((root.hasLeading && leadingSlot.width > 0) || (root.hasIcon && leadIcon.width > 0))

    function pushMeasuredLength() {
        root.controller?.setDestinationContentLength(root.activityId, root.isVertical ? compactColumn.implicitHeight : compactRow.implicitWidth);
    }

    function pushSplit() {
        root.controller?.setFaceSplit(root.activityId, root.ears ? 0 : NaN);
    }

    Component.onCompleted: {
        root.pushMeasuredLength();
        root.pushSplit();
    }
    onIsVerticalChanged: root.pushMeasuredLength()
    onEarsChanged: root.pushSplit()
    onActivityIdChanged: {
        Qt.callLater(root.pushMeasuredLength);
        root.pushSplit();
    }
    onLabelChanged: Qt.callLater(root.pushMeasuredLength)
    onValueChanged: Qt.callLater(root.pushMeasuredLength)
    onDenseChanged: Qt.callLater(root.pushMeasuredLength)

    Row {
        id: compactRow

        anchors.centerIn: parent
        visible: !root.isVertical
        spacing: Theme.spacingS
        leftPadding: root.ears ? Math.max(0, root.trailLength - root.leadLength) : 0
        rightPadding: root.ears ? Math.max(0, root.leadLength - root.trailLength) : 0

        onImplicitWidthChanged: Qt.callLater(root.pushMeasuredLength)

        Loader {
            id: leadingSlot

            anchors.verticalCenter: parent.verticalCenter
            active: !root.isVertical && root.leading !== null
            visible: active
            sourceComponent: root.leading
        }

        Item {
            anchors.verticalCenter: parent.verticalCenter
            visible: root.hasIcon
            width: root.hasBadge ? root.badgeSize : leadIcon.implicitWidth
            height: root.hasBadge ? root.badgeSize : leadIcon.implicitHeight

            Rectangle {
                anchors.fill: parent
                visible: root.hasBadge
                radius: Math.min(width, height) / 2
                color: root.badgeFill
                border.width: Theme.dividerWidth
                border.color: Theme.outlineVariant
            }

            DIcon {
                id: leadIcon

                anchors.centerIn: parent
                name: root.iconName
                size: Theme.iconSizeSmall
                color: root.hasBadge ? root.badgeIconColor : root.iconColor
            }
        }

        Item {
            visible: root.ears
            width: Math.max(0, (root.controller?.notchGap ?? 0) - compactRow.spacing * 2)
            height: 1
        }

        StyledText {
            id: labelText

            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(implicitWidth, root.labelWidth)
            text: root.label
            color: root.foreground
            font.pixelSize: root.dense ? Theme.fontSizeSmall : Theme.fontSizeMedium
            font.weight: Theme.fontWeightMedium
        }

        Rectangle {
            id: valueSlot

            anchors.verticalCenter: parent.verticalCenter
            visible: root.value !== ""
            width: root.valuePill ? valueText.implicitWidth + Theme.spacingS * 2 : valueText.implicitWidth
            height: root.valuePill ? Math.max(valueText.implicitHeight, Math.min(valueText.implicitHeight + Theme.spacingXXS * 2, Math.max(Theme.iconSizeSmall, root.compactCross - Theme.spacingXS * 2))) : valueText.implicitHeight
            radius: Math.min(width, height) / 2
            color: root.valuePill ? Theme.withAlpha(Theme.chipSurface, 0.78) : "transparent"
            border.width: root.valuePill ? Theme.dividerWidth : 0
            border.color: Theme.outlineVariant

            StyledText {
                id: valueText

                anchors.centerIn: parent
                text: root.value
                color: root.valuePill ? root.foreground : root.secondaryForeground
                font.pixelSize: root.valuePill || root.dense ? Theme.fontSizeSmall : Theme.fontSizeMedium
                font.weight: root.valuePill ? Theme.fontWeightMedium : Theme.fontWeight
            }
        }

        Loader {
            id: trailingSlot

            anchors.verticalCenter: parent.verticalCenter
            active: !root.isVertical && root.trailing !== null
            visible: active
            sourceComponent: root.trailing
        }
    }

    // The pill is only as wide as the strip on a side edge, so the label is dropped.
    Column {
        id: compactColumn

        anchors.centerIn: parent
        visible: root.isVertical
        spacing: Theme.spacingXS

        onImplicitHeightChanged: root.pushMeasuredLength()

        Loader {
            anchors.horizontalCenter: parent.horizontalCenter
            active: root.isVertical && root.leading !== null
            visible: active
            sourceComponent: root.leading
        }

        DIcon {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: root.iconName !== ""
            name: root.iconName
            size: Theme.iconSizeSmall
            color: root.iconColor
        }

        StyledText {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: root.value !== ""
            text: root.value
            color: root.secondaryForeground
            font.pixelSize: Theme.fontSizeSmall
        }

        Loader {
            anchors.horizontalCenter: parent.horizontalCenter
            active: root.isVertical && root.trailing !== null
            visible: active
            sourceComponent: root.trailing
        }
    }
}
