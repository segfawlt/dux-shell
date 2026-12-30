pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Common
import qs.Services
import qs.Widgets

PanelWindow {
    id: root

    required property string barId

    readonly property bool popup: true
    readonly property alias body: body
    readonly property var barConfig: SettingsData.getBarConfig(root.barId)
    readonly property var islandController: body.islandController
    readonly property int launcherResultCount: body.launcherResultCount
    readonly property int hostOriginX: body.hostOriginX
    readonly property int hostOriginY: body.hostOriginY
    readonly property bool isVertical: body.isVertical
    readonly property string edge: body.edge
    readonly property int edgeClearance: ShellLayout.popupEdgeClearance(root.screen, root.edge)
    readonly property bool frameStyled: ShellLayout.forScreen(root.screen)?.frameStyled ?? false
    readonly property int dBarLayer: LayerShell.fromEnv("DMS_DANKISLAND_LAYER", WlrLayer.Overlay)

    function requestKeyboardFocus() {
        body.requestKeyboardFocus();
    }

    function containsGlobalPoint(gx, gy, padding) {
        return body.containsGlobalPoint(gx, gy, padding);
    }

    color: "transparent"
    exclusiveZone: -1
    WlrLayershell.namespace: "dms:dankisland"
    WlrLayershell.layer: root.dBarLayer
    WlrLayershell.keyboardFocus: body.popupShowing ? islandChrome.keyboardFocusPolicy : WlrKeyboardFocus.None
    BackgroundEffect.blurRegion: !body.popupDormant && (body.popupShowing || !body.popupBelowFloatingBar) && BlurService.enabled && BlurService.available && body.surfaceOpacity > 0 && body.surfaceOpacity < 1 ? surfaceBlurRegion : null

    Region {
        id: surfaceBlurRegion

        readonly property real left: body.x + body.currentVisualX
        readonly property real top: body.y + body.currentVisualY

        x: Math.ceil(left)
        y: Math.ceil(top)
        width: Math.max(0, Math.floor(left + body.currentVisualWidth) - x)
        height: Math.max(0, Math.floor(top + body.currentVisualHeight) - y)
        radius: Math.ceil(body.currentSurfaceRadius)
    }

    anchors {
        top: !root.isVertical ? root.edge === "top" : true
        bottom: !root.isVertical ? root.edge === "bottom" : true
        left: !root.isVertical ? true : root.edge === "left"
        right: !root.isVertical ? true : root.edge === "right"
    }

    margins {
        top: root.edge === "top" ? root.edgeClearance : (root.isVertical && root.frameStyled ? ShellLayout.popupEdgeClearance(root.screen, "top") : 0)
        bottom: root.edge === "bottom" ? root.edgeClearance : (root.isVertical && root.frameStyled ? ShellLayout.popupEdgeClearance(root.screen, "bottom") : 0)
        left: root.edge === "left" ? root.edgeClearance : (!root.isVertical && root.frameStyled ? ShellLayout.popupEdgeClearance(root.screen, "left") : 0)
        right: root.edge === "right" ? root.edgeClearance : (!root.isVertical && root.frameStyled ? ShellLayout.popupEdgeClearance(root.screen, "right") : 0)
    }

    implicitHeight: !root.isVertical ? body.hostThickness : 0
    implicitWidth: root.isVertical ? body.hostThickness : 0

    mask: Region {
        Region {
            item: body.popupShowing ? islandChrome.maskItem : null
        }

        Region {
            item: body.popupShowing ? islandChrome.fittsStripItem : null
        }
    }

    Component.onCompleted: {
        KeyboardFocus.registerBarWindow(root);
        SurfaceRecovery.track(root);
    }
    Component.onDestruction: {
        KeyboardFocus.unregisterBarWindow(root);
        SurfaceRecovery.untrack(root);
    }

    IslandHostChrome {
        id: islandChrome

        window: root
        host: body
    }

    IslandBarHost {
        id: body

        anchors.fill: parent
        popupHost: true
        barConfig: root.barConfig
        screen: root.screen
        hostWindow: root
        barId: root.barId
    }

    Binding {
        target: body
        property: "dismissWindow"
        value: dismissWindow
    }

    DIdleSurface {
        id: dismissWindow

        screen: root.screen
        active: body.islandController.outsideClickCollapses && !PopoutManager.screenshotActive
        renders: false

        WlrLayershell.namespace: "dms:dankisland:dismiss"
        WlrLayershell.layer: root.dBarLayer
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        mask: Region {
            item: dismissWindow.active ? dismissMask : null

            Region {
                item: islandHole
                intersection: Intersection.Subtract
            }

            Region {
                item: fittsStripHole
                intersection: Intersection.Subtract
            }
        }

        Rectangle {
            id: dismissMask

            anchors.fill: parent
            visible: false
            color: "transparent"
        }

        Item {
            id: islandHole

            readonly property var mask: dismissWindow.active ? body.inputMaskItem ?? null : null
            x: mask ? mask.x + root.hostOriginX : 0
            y: mask ? mask.y + root.hostOriginY : 0
            width: mask?.width ?? 0
            height: mask?.height ?? 0
        }

        Item {
            id: fittsStripHole

            readonly property var strip: dismissWindow.active ? body.fittsStripItem ?? null : null
            x: strip ? strip.x + root.hostOriginX : 0
            y: strip ? strip.y + root.hostOriginY : 0
            width: strip?.visible ? strip.width : 0
            height: strip?.visible ? strip.height : 0
        }

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton

            onPressed: mouse => {
                body.islandController.requestCollapse();
                mouse.accepted = true;
            }
        }
    }
}
