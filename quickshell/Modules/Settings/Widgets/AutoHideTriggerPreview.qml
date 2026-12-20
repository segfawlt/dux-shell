pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Common

Variants {
    id: root

    readonly property var targetScreen: SettingsUiState.triggerPreviewScreenName ? ShellLayout.screenForName(SettingsUiState.triggerPreviewScreenName) : null

    model: root.targetScreen ? [root.targetScreen] : []

    PanelWindow {
        id: previewWindow

        required property var modelData
        readonly property var box: SettingsUiState.triggerPreviewRect
        readonly property string edge: box?.side ?? "top"
        readonly property real innerRadius: Math.min(Theme.cornerRadiusXS, Math.floor(Math.min(detectionRect.width, detectionRect.height) / 2))

        screen: modelData
        visible: (box?.width ?? 0) > 0 && (box?.height ?? 0) > 0
        color: "transparent"

        WlrLayershell.namespace: "dms:autohide-trigger-preview"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.exclusiveZone: -1
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }

        mask: Region {}

        Item {
            anchors.fill: parent
            opacity: SettingsUiState.triggerPreviewActive ? 1 : 0

            Behavior on opacity {
                NumberAnimation {
                    duration: Theme.expressiveDurations.expressiveFastEffects
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Theme.expressiveCurves.expressiveFastEffects
                }
            }

            Rectangle {
                id: detectionRect

                x: previewWindow.box?.x ?? 0
                y: previewWindow.box?.y ?? 0
                width: previewWindow.box?.width ?? 0
                height: previewWindow.box?.height ?? 0
                color: Theme.withAlpha(Theme.primary, Theme.tonalTintAlpha)
                border.color: Theme.primary
                border.width: Math.max(Theme.outlineWidth, Theme.layerOutlineWidth)
                topLeftRadius: previewWindow.edge === "top" || previewWindow.edge === "left" ? 0 : previewWindow.innerRadius
                topRightRadius: previewWindow.edge === "top" || previewWindow.edge === "right" ? 0 : previewWindow.innerRadius
                bottomLeftRadius: previewWindow.edge === "bottom" || previewWindow.edge === "left" ? 0 : previewWindow.innerRadius
                bottomRightRadius: previewWindow.edge === "bottom" || previewWindow.edge === "right" ? 0 : previewWindow.innerRadius
            }
        }
    }
}
