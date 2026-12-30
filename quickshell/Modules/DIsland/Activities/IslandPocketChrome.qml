pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.DCommon.Widgets

FocusScope {
    id: root

    property string iconName: ""
    property string badgeRole: "primary"
    property string title: ""
    property string subtitle: ""
    property string diveLabel: ""
    property string diveIcon: ""
    property bool headerVisible: true
    property bool showClose: true
    property bool scrollable: true
    property real bodySpacing: Theme.spacingM
    property real contentPadding: Theme.spacingM
    default property alias contentData: bodyContainer.data

    signal diveRequested
    signal closeRequested

    LayoutMirroring.enabled: I18n.isRtl
    LayoutMirroring.childrenInherit: true

    readonly property color badgeFill: {
        switch (root.badgeRole) {
        case "error":
            return Theme.errorContainer;
        case "warning":
            return Theme.blend(Theme.chipSurface, Theme.warning, 0.28);
        case "secondary":
            return Theme.secondaryContainer;
        case "neutral":
            return Theme.chipSurface;
        default:
            return Theme.primaryContainer;
        }
    }
    readonly property color badgeIconColor: {
        switch (root.badgeRole) {
        case "error":
            return Theme.onErrorContainer;
        case "warning":
            return Theme.surfaceText;
        case "secondary":
            return Theme.onSecondaryContainer;
        case "neutral":
            return Theme.surfaceText;
        default:
            return Theme.onPrimaryContainer;
        }
    }

    implicitHeight: (root.headerVisible ? headerRow.implicitHeight + root.bodySpacing : 0) + bodyContainer.implicitHeight + root.contentPadding * 2

    function focusFace() {
        if (root.headerVisible && root.diveLabel !== "") {
            diveButton.forceActiveFocus(Qt.TabFocusReason);
            return true;
        }
        if (root.headerVisible && root.showClose) {
            closeButton.forceActiveFocus(Qt.TabFocusReason);
            return true;
        }
        root.forceActiveFocus(Qt.TabFocusReason);
        return true;
    }

    Item {
        id: chromeFrame

        anchors.fill: parent
        anchors.margins: root.contentPadding

        Item {
            id: headerRow

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            height: Math.max(badge.height, titleColumn.implicitHeight, trailingRow.implicitHeight)
            implicitHeight: height
            visible: root.headerVisible

            Rectangle {
                id: badge

                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                width: Theme.buttonHeightXS
                height: width
                radius: width / 2
                visible: root.iconName !== ""
                color: root.badgeFill
                border.width: Theme.dividerWidth
                border.color: Theme.outlineVariant

                DIcon {
                    anchors.centerIn: parent
                    name: root.iconName
                    size: Theme.iconSizeSmall
                    color: root.badgeIconColor
                }
            }

            Column {
                id: titleColumn

                anchors.left: badge.visible ? badge.right : parent.left
                anchors.leftMargin: badge.visible ? Theme.spacingS : 0
                anchors.right: trailingRow.left
                anchors.rightMargin: Theme.spacingS
                anchors.verticalCenter: parent.verticalCenter
                spacing: 0

                StyledText {
                    width: parent.width
                    text: root.title
                    textFormat: Text.PlainText
                    color: Theme.surfaceText
                    font.pixelSize: Theme.fontSizeMedium
                    font.weight: Theme.fontWeightMedium
                    elide: Text.ElideRight
                }

                StyledText {
                    width: parent.width
                    visible: text.length > 0
                    text: root.subtitle
                    textFormat: Text.PlainText
                    color: Theme.surfaceTextSecondary
                    font.pixelSize: Theme.fontSizeSmall
                    elide: Text.ElideRight
                }
            }

            Row {
                id: trailingRow

                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.spacingXS

                DButton {
                    id: diveButton

                    anchors.verticalCenter: parent.verticalCenter
                    visible: root.diveLabel !== ""
                    variant: "tonal"
                    buttonHeight: Theme.buttonHeightXS
                    iconName: root.diveIcon
                    iconSize: Theme.iconSizeSmall
                    text: root.diveLabel
                    onClicked: root.diveRequested()
                }

                DActionButton {
                    id: closeButton

                    anchors.verticalCenter: parent.verticalCenter
                    visible: root.showClose
                    iconName: "close"
                    buttonSize: Theme.buttonHeightXS
                    iconSize: Theme.iconSizeSmall
                    Accessible.name: I18n.tr("Close")
                    onClicked: root.closeRequested()
                }
            }
        }

        DFlickable {
            id: bodyFlickable

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: root.headerVisible ? headerRow.bottom : parent.top
            anchors.topMargin: root.headerVisible ? root.bodySpacing : 0
            anchors.bottom: parent.bottom
            clip: true
            contentWidth: width
            contentHeight: bodyContainer.implicitHeight
            interactive: root.scrollable && contentHeight > height + 1
            fadeEdges: root.scrollable && contentHeight > height + 1

            Column {
                id: bodyContainer

                width: bodyFlickable.width
                spacing: Theme.spacingS
            }
        }
    }
}
