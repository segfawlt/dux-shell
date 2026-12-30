pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Services
import "../../../Common/IslandGoodies.js" as Goodies

DestinationCompact {
    id: root

    required property var systemModel

    readonly property bool expandable: Goodies.canExpandSystemActivity(root.systemModel.kind) && root.systemModel.hasExpandedDetails
    readonly property string stateRole: {
        switch (root.systemModel.kind) {
        case "lowbattery":
        case "privacy":
            return "error";
        case "bluetooth":
        case "charging":
        case "audiooutput":
        case "powerprofile":
            return "primary";
        case "keyboardlayout":
        case "inputmethod":
            return "secondary";
        case "dnd":
        case "idleinhibitor":
        case "airplanemode":
        case "capslock":
        case "numlock":
        case "touchpad":
            return root.systemModel.displayValue === I18n.tr("Off") ? "neutral" : "secondary";
        default:
            return "neutral";
        }
    }

    activityId: root.systemModel.kind
    iconName: root.systemModel.iconName
    label: root.systemModel.title
    value: root.systemModel.displayValue
    badgeRole: root.stateRole
    valuePill: root.systemModel.displayValue !== ""

    IslandSlotHoverArea {
        anchors.fill: parent
        controller: root.controller
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton
        cursorShape: root.expandable || (root.systemModel.kind === "keyboardlayout" && KeyboardLayoutService.available) ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: event => {
            if (event.button === Qt.MiddleButton) {
                if (root.systemModel.hasQuickToggle) {
                    root.systemModel.toggleQuickState();
                    return;
                }
                if (root.systemModel.kind === "bluetooth" && BluetoothService.available && !BluetoothService.connecting) {
                    BluetoothService.toggleBluetooth();
                    return;
                }
                if ((root.systemModel.kind === "charging" || root.systemModel.kind === "lowbattery") && PowerProfileWatcher.available) {
                    SessionData.suppressOSDTemporarily();
                    PowerProfileWatcher.cycleProfile();
                    return;
                }
                return;
            }
            if ((event.modifiers & Qt.ShiftModifier) && root.systemModel.controlCenterSection !== "") {
                root.controller.requestControlCenter(root.systemModel.controlCenterSection, false);
                return;
            }
            if (root.systemModel.kind === "keyboardlayout" && KeyboardLayoutService.available) {
                KeyboardLayoutService.cycle();
                return;
            }
            if (!root.expandable || !root.controller.requestExpand(true))
                root.controller.requestCollapse();
        }
    }
}
