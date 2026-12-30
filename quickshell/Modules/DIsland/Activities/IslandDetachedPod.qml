pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Services
import qs.Widgets
import qs.DCommon.Widgets

Item {
    id: root

    required property var controller
    required property var entry
    required property string entryKey
    required property bool shown
    property var barBody: null
    property bool borderEnabled: true
    property bool shadowEnabled: false
    property string shadowDirection: "top"
    property color baseSurfaceColor: Theme.hostSurface
    property color defaultBorderColor: Theme.outlineMedium
    property color defaultForeground: Theme.surfaceText
    property real targetAlong: 0
    property real tuckedAlong: 0
    property real trackOffset: 0
    property real crossPos: 0
    property real podCross: 34
    property real morphProgress: 0
    property bool reducedMotion: false
    property real _wheelAccumulator: 0

    readonly property bool isVertical: root.controller.isVertical
    readonly property bool isVolumePeek: root.entry?.source === "volumepeek-bar" || root.entry?.source === "volumepeek-ring"
    readonly property bool isTimer: root.entry?.source === "timer"
    readonly property bool isPrivacy: root.entry?.source === "privacy"
    readonly property bool isDrive: root.entry?.source === "drive"
    readonly property bool isPodHovered: podMouse.containsMouse && root.visible && root.enabled
    readonly property bool activityColors: SettingsData.islandSetting(root.controller.barConfig, "islandActivityColors") && !SettingsData.islandSetting(root.controller.barConfig, "islandHighContrast")
    readonly property string semanticRole: root.entry?.severity || root.entry?.background || ""
    readonly property bool isError: root.semanticRole === "error" || root.entry?.source === "recording"
    readonly property bool isWarning: root.semanticRole === "warning"
    readonly property bool isPrimary: root.isTimer || root.semanticRole === "primaryContainer"
    readonly property bool semanticTintAllowed: !SettingsData.islandSetting(root.controller.barConfig, "islandHighContrast") && (root.activityColors || root.isError || root.isWarning || root.isTimer)
    readonly property color podFill: {
        if (!root.semanticTintAllowed)
            return root.baseSurfaceColor;
        if (root.isError)
            return Theme.blend(root.baseSurfaceColor, Theme.errorContainer, 0.42);
        if (root.isWarning)
            return Theme.blend(root.baseSurfaceColor, Theme.warning, 0.22);
        if (root.isPrimary)
            return Theme.blend(root.baseSurfaceColor, Theme.primaryContainer, 0.28);
        return root.baseSurfaceColor;
    }
    readonly property color podBorder: {
        if (!root.borderEnabled)
            return "transparent";
        if (podMouse.containsMouse)
            return Theme.outlineButton;
        if (root.semanticTintAllowed) {
            if (root.isError)
                return Theme.withAlpha(Theme.error, 0.6);
            if (root.isWarning)
                return Theme.withAlpha(Theme.warning, 0.55);
            if (root.isPrimary)
                return Theme.withAlpha(Theme.primary, 0.45);
        }
        return root.defaultBorderColor;
    }
    readonly property color podForeground: root.activityColors && root.entry?.foreground ? root.controller.roleForeground(root.entry.foreground) : root.defaultForeground
    readonly property real measuredAlong: root.isVertical ? root.podCross : Math.min(root.controller.stableSlotMaxLength, Math.max(root.podCross, face.measuredLength + Theme.spacingXS))
    readonly property bool wanted: root.shown && !root.controller.expanded && root.morphProgress < 0.25
    readonly property real alongPos: root.tuckedAlong + (root.dockedAlong - root.tuckedAlong) * root.emerged + root.trackOffset
    property real dockedAlong: 0
    property real emerged: 0
    property bool hoverCounted: false
    property string _heldExpirySource: ""
    property string _heldExpiryId: ""
    property bool blurRegistered: false
    readonly property bool blurWanted: root.barBody !== null && root.visible && root.podFill.a > 0 && root.podFill.a < 1

    signal retired(string key)

    function syncBlurRegistration() {
        if (root.blurWanted === root.blurRegistered)
            return;
        if (!root.barBody) {
            root.blurRegistered = false;
            return;
        }
        root.blurRegistered = root.blurWanted;
        if (root.blurRegistered)
            root.barBody.registerBlurWidget(capsule);
        else
            root.barBody.unregisterBlurWidget(capsule);
    }

    function syncExpiryHold(held) {
        if (held) {
            const nextSource = root.entry?.source ?? "";
            const nextId = root.entry?.id ?? "";
            if (!nextSource || !nextId)
                return;
            if (root._heldExpirySource === nextSource && root._heldExpiryId === nextId)
                return;
            if (root._heldExpirySource && root._heldExpiryId)
                IslandActivityService.setExpiryHeld(root._heldExpirySource, root._heldExpiryId, false);
            root._heldExpirySource = nextSource;
            root._heldExpiryId = nextId;
            IslandActivityService.setExpiryHeld(nextSource, nextId, true);
            return;
        }
        if (!root._heldExpirySource || !root._heldExpiryId)
            return;
        const prevSource = root._heldExpirySource;
        const prevId = root._heldExpiryId;
        root._heldExpirySource = "";
        root._heldExpiryId = "";
        IslandActivityService.setExpiryHeld(prevSource, prevId, false);
    }

    function syncWanted() {
        root.emerged = root.wanted ? 1 : 0;
        if (!root.shown && root.emerged <= 0.001) {
            const key = root.entryKey;
            Qt.callLater(() => root.retired(key));
        }
    }

    function wheelDirection(delta) {
        if (Math.abs(delta) >= 120 && Math.abs(delta) % 120 === 0)
            return delta > 0 ? 1 : -1;
        root._wheelAccumulator += delta;
        if (Math.abs(root._wheelAccumulator) < 100)
            return 0;
        const dir = root._wheelAccumulator > 0 ? 1 : -1;
        root._wheelAccumulator = 0;
        return dir;
    }

    function syncHoverState() {
        const wanted = root.isPodHovered;
        if (wanted === root.hoverCounted)
            return;
        root.hoverCounted = wanted;
        if (wanted) {
            root.controller.slotHoverEntered();
            root.syncExpiryHold(true);
        } else {
            root.controller.slotHoverExited();
            root.syncExpiryHold(false);
        }
    }

    onIsPodHoveredChanged: root.syncHoverState()
    onBlurWantedChanged: root.syncBlurRegistration()
    onBarBodyChanged: root.syncBlurRegistration()
    onWantedChanged: root.syncWanted()
    onShownChanged: root.syncWanted()
    onEmergedChanged: {
        if (!root.shown && root.emerged <= 0.001) {
            const key = root.entryKey;
            Qt.callLater(() => root.retired(key));
        }
    }
    onTargetAlongChanged: {
        if (root.shown)
            root.dockedAlong = root.targetAlong;
    }
    Component.onCompleted: {
        root.dockedAlong = root.targetAlong;
        if (root.wanted)
            root.emerged = 1;
        root.syncBlurRegistration();
    }
    Component.onDestruction: {
        if (root.blurRegistered && root.barBody) {
            root.blurRegistered = false;
            root.barBody.unregisterBlurWidget(capsule);
        }
        if (root.hoverCounted) {
            root.hoverCounted = false;
            root.controller.slotHoverExited();
            root.syncExpiryHold(false);
        }
    }

    Behavior on emerged {
        NumberAnimation {
            duration: root.reducedMotion ? 0 : Theme.expressiveDurations.expressiveDefaultSpatial
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Theme.expressiveCurves.expressiveDefaultSpatial
        }
    }

    Behavior on dockedAlong {
        enabled: !root.reducedMotion && root.shown && root.emerged > 0.15 && Math.abs(root.trackOffset) < 0.5
        NumberAnimation {
            duration: Theme.expressiveDurations.expressiveFastSpatial
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Theme.expressiveCurves.expressiveFastSpatial
        }
    }

    x: root.isVertical ? root.crossPos : root.alongPos
    y: root.isVertical ? root.alongPos : root.crossPos
    width: root.isVertical ? root.podCross : root.measuredAlong
    height: root.isVertical ? root.measuredAlong : root.podCross
    scale: 0.76 + 0.24 * root.emerged
    opacity: Math.max(0, Math.min(1, root.emerged * (1 - root.morphProgress)))
    visible: root.opacity > 0.001
    enabled: root.shown && root.emerged >= 0.45 && root.morphProgress < 0.5

    Loader {
        anchors.fill: capsule
        z: capsule.z - 1
        active: root.shadowEnabled
        sourceComponent: ElevationShadow {
            level: Theme.elevationLevel2
            direction: root.shadowDirection
            fallbackOffset: Theme.spacingXS
            targetColor: "transparent"
            topLeftRadius: capsule.radius
            topRightRadius: capsule.radius
            bottomLeftRadius: capsule.radius
            bottomRightRadius: capsule.radius
        }
    }

    Rectangle {
        id: capsule

        readonly property real blurRadius: capsule.radius

        anchors.fill: parent
        radius: Math.min(width, height) / 2
        color: podMouse.pressed ? Theme.blend(root.podFill, root.podForeground, Theme.stateLayerPressed) : (podMouse.containsMouse ? Theme.blend(root.podFill, root.podForeground, Theme.surfaceTextHover.a) : root.podFill)
        border.width: root.borderEnabled ? Theme.layerOutlineWidth : 0
        border.color: root.podBorder

        Behavior on border.color {
            ColorAnimation {
                duration: root.reducedMotion ? 0 : Theme.expressiveDurations.expressiveFastEffects
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Theme.expressiveCurves.expressiveFastEffects
            }
        }

        Behavior on color {
            ColorAnimation {
                duration: root.reducedMotion ? 0 : Theme.expressiveDurations.expressiveFastEffects
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Theme.expressiveCurves.expressiveFastEffects
            }
        }

        Rectangle {
            anchors.fill: parent
            anchors.margins: capsule.border.width
            radius: Math.max(0, capsule.radius - capsule.border.width)
            color: "transparent"
            border.width: root.borderEnabled && !Theme.lightSurfaces ? Theme.dividerWidth : 0
            border.color: Theme.withAlpha(Theme.surfaceText, 0.06)
        }

        LiveActivityFace {
            id: face

            anchors.fill: parent
            controller: root.controller
            activity: root.entry
            foreground: root.podForeground
            stable: true
            trackSize: false
        }

        MouseArea {
            id: podMouse

            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.MiddleButton
            cursorShape: Qt.PointingHandCursor
            Accessible.role: Accessible.Button
            Accessible.name: root.entry?.title ?? ""
            Accessible.description: root.entry?.subtitle ?? ""

            onPressed: root.controller.hoverOpenTimer.stop()
            onPressAndHold: root.controller.openPocketForEntry(root.entry, true)
            onWheel: wheel => {
                if (root.isVolumePeek) {
                    const dir = root.wheelDirection(wheel.angleDelta.y || wheel.angleDelta.x);
                    if (dir !== 0 && AudioService.sink?.audio) {
                        SessionData.suppressOSDTemporarily();
                        AudioService.adjustDefaultSinkVolume(AudioService.wheelVolumeStep, dir);
                        AudioService.playVolumeChangeSoundIfEnabled();
                    }
                    wheel.accepted = true;
                    return;
                }
                if (root.isTimer) {
                    const dir = root.wheelDirection(wheel.angleDelta.y || wheel.angleDelta.x);
                    if (dir !== 0)
                        IslandBuiltinService.addTimerSeconds(dir * 15, root.entry.id);
                    wheel.accepted = true;
                    return;
                }
                wheel.accepted = false;
            }
            onClicked: mouse => {
                if (mouse.wasHeld)
                    return;
                if (mouse.button === Qt.MiddleButton) {
                    if (root.isVolumePeek) {
                        if (AudioService.sink?.audio) {
                            SessionData.suppressOSDTemporarily();
                            AudioService.toggleMute();
                        }
                        return;
                    }
                    if (root.isPrivacy) {
                        if (AudioService.source?.audio) {
                            SessionData.suppressOSDTemporarily();
                            AudioService.toggleMicMute();
                        }
                        return;
                    }
                    if (root.isTimer) {
                        IslandActivityService.invoke("timer", root.entry.id, "add60");
                        return;
                    }
                    if (root.isDrive) {
                        IslandActivityService.invoke("drive", root.entry.id, "open");
                        return;
                    }
                    const firstAction = (root.entry?.actions ?? []).find(action => action?.enabled !== false && action?.id);
                    if (firstAction)
                        IslandActivityService.invoke(root.entry.source, root.entry.id, firstAction.id);
                    return;
                }
                if (mouse.modifiers & Qt.ShiftModifier) {
                    if (root.isVolumePeek) {
                        root.controller.requestControlCenter("audioOutput", false);
                        return;
                    }
                    if (root.isPrivacy) {
                        root.controller.requestControlCenter("audioInput", false);
                        return;
                    }
                }
                root.controller.openStableEntry(root.entry, true);
            }
        }
    }
}
