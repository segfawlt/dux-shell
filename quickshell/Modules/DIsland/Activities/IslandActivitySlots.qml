pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Services
import qs.Widgets
import qs.DCommon.Widgets
import "../../../Common/IslandActivities.js" as Activities

Item {
    id: root
    required property var controller
    required property string position
    property color foreground: Theme.surfaceText
    readonly property var entries: controller.stableActivities.filter(entry => entry.position === position)
    readonly property bool vertical: controller.isVertical
    readonly property bool occupied: slotModel.count > 0
    readonly property bool highContrast: !controller.embedded && SettingsData.islandSetting(controller.barConfig, "islandHighContrast")
    readonly property bool activityColors: SettingsData.islandSetting(controller.barConfig, "islandActivityColors") && !highContrast
    readonly property real endPadding: (vertical ? layout.implicitHeight : layout.implicitWidth) > 0 ? (controller.embedded ? Theme.spacingXS : Theme.spacingM) : 0
    property var slotSnapshots: ({})
    implicitWidth: vertical ? controller.compactFaceThickness : layout.implicitWidth + endPadding
    implicitHeight: vertical ? layout.implicitHeight + endPadding : controller.compactFaceThickness

    function updateLength() {
        controller.setStableSlotLength(position, vertical ? implicitHeight : implicitWidth);
    }
    function indexOf(key) {
        for (let i = 0; i < slotModel.count; i++) {
            if (slotModel.get(i).entryKey === key)
                return i;
        }
        return -1;
    }
    function syncEntries() {
        if (!slotModel)
            return;
        const nextSnaps = Object.assign({}, root.slotSnapshots);
        let snapsChanged = false;
        for (let i = 0; i < entries.length; i++) {
            const entry = entries[i];
            const key = Activities.identity(entry);
            if (!nextSnaps[key] || nextSnaps[key].revision !== entry.revision) {
                nextSnaps[key] = entry;
                snapsChanged = true;
            }
            const index = indexOf(key);
            if (index < 0) {
                slotModel.append({
                    entryKey: key
                });
                if (slotModel.count - 1 !== i)
                    slotModel.move(slotModel.count - 1, i, 1);
            } else if (index !== i) {
                slotModel.move(index, i, 1);
            }
        }
        if (snapsChanged)
            root.slotSnapshots = nextSnaps;
        updateLength();
    }
    function removeRetiredSlot(key) {
        if (entries.some(entry => Activities.identity(entry) === key))
            return;
        const index = indexOf(key);
        if (index >= 0)
            slotModel.remove(index);
        if (key in root.slotSnapshots) {
            const copy = Object.assign({}, root.slotSnapshots);
            delete copy[key];
            root.slotSnapshots = copy;
        }
        updateLength();
    }
    function handleMiddleClick(entry) {
        if (!entry)
            return;
        if (entry.source === "volumepeek-bar" || entry.source === "volumepeek-ring") {
            if (AudioService.sink?.audio) {
                SessionData.suppressOSDTemporarily();
                AudioService.toggleMute();
            }
            return;
        }
        if (entry.source === "privacy" && AudioService.source?.audio) {
            SessionData.suppressOSDTemporarily();
            AudioService.toggleMicMute();
            return;
        }
        if (entry.source === "timer") {
            IslandActivityService.invoke("timer", entry.id, "add60");
            return;
        }
        if (entry.source === "drive") {
            IslandActivityService.invoke("drive", entry.id, "open");
            return;
        }
        const firstAction = (entry.actions ?? []).find(action => action?.enabled !== false && action?.id);
        if (firstAction)
            IslandActivityService.invoke(entry.source, entry.id, firstAction.id);
    }
    onImplicitWidthChanged: updateLength()
    onImplicitHeightChanged: updateLength()
    onEntriesChanged: syncEntries()
    Component.onCompleted: syncEntries()
    Component.onDestruction: controller.setStableSlotLength(position, 0)

    ListModel {
        id: slotModel
    }

    Grid {
        id: layout
        anchors.centerIn: parent
        columns: root.vertical ? 1 : Math.max(1, repeater.count)
        spacing: root.controller.compactDense ? Theme.spacingXS : Theme.spacingS

        Repeater {
            id: repeater
            model: slotModel

            FadePresence {
                id: slot
                required property string entryKey
                readonly property var entry: root.entries.find(item => Activities.identity(item) === slot.entryKey) ?? root.slotSnapshots[slot.entryKey] ?? null
                shown: root.entries.some(item => Activities.identity(item) === slot.entryKey)
                // A slot hidden before its fade-in starts never changes opacity, so watch retained.
                onRetainedChanged: {
                    if (!retained) {
                        const key = entryKey;
                        Qt.callLater(() => root.removeRetiredSlot(key));
                    }
                }
                // Like the home slots: aiming at a click target must not peek the dashboard.
                readonly property bool hoverCounted: slotButton.hovered && enabled
                property string _heldExpirySource: ""
                property string _heldExpiryId: ""

                function syncExpiryHold(held) {
                    if (held) {
                        const nextSource = slot.entry?.source ?? "";
                        const nextId = slot.entry?.id ?? "";
                        if (!nextSource || !nextId)
                            return;
                        if (slot._heldExpirySource === nextSource && slot._heldExpiryId === nextId)
                            return;
                        if (slot._heldExpirySource && slot._heldExpiryId)
                            IslandActivityService.setExpiryHeld(slot._heldExpirySource, slot._heldExpiryId, false);
                        slot._heldExpirySource = nextSource;
                        slot._heldExpiryId = nextId;
                        IslandActivityService.setExpiryHeld(nextSource, nextId, true);
                        return;
                    }
                    if (!slot._heldExpirySource || !slot._heldExpiryId)
                        return;
                    const prevSource = slot._heldExpirySource;
                    const prevId = slot._heldExpiryId;
                    slot._heldExpirySource = "";
                    slot._heldExpiryId = "";
                    IslandActivityService.setExpiryHeld(prevSource, prevId, false);
                }

                onHoverCountedChanged: {
                    if (hoverCounted) {
                        root.controller.slotHoverEntered();
                        slot.syncExpiryHold(true);
                    } else {
                        root.controller.slotHoverExited();
                        slot.syncExpiryHold(false);
                    }
                }
                Component.onDestruction: {
                    if (hoverCounted)
                        root.controller.slotHoverExited();
                    if (slot._heldExpirySource !== "")
                        slot.syncExpiryHold(false);
                }
                readonly property real slotMargin: Theme.spacingXXS
                readonly property string semanticRole: slot.entry?.severity || slot.entry?.background || ""
                readonly property bool isError: semanticRole === "error" || slot.entry?.source === "recording"
                readonly property bool isWarning: semanticRole === "warning"
                readonly property bool isPrimary: slot.entry?.source === "timer" || semanticRole === "primaryContainer"
                readonly property bool semanticTint: !root.highContrast && (root.activityColors || isError || isWarning || isPrimary)
                readonly property color baseChipFill: root.highContrast ? Theme.withAlpha(root.foreground, 0.12) : Theme.withAlpha(Theme.chipSurface, 0.55)
                readonly property color chipFill: !semanticTint ? baseChipFill : isError ? Theme.withAlpha(Theme.errorContainer, 0.5) : isWarning ? Theme.withAlpha(Theme.warning, 0.24) : isPrimary ? Theme.withAlpha(Theme.primaryContainer, 0.36) : baseChipFill
                readonly property color chipBorder: root.highContrast ? Theme.withAlpha(root.foreground, 0.5) : (!semanticTint ? Theme.outlineVariant : isError ? Theme.withAlpha(Theme.error, 0.55) : isWarning ? Theme.withAlpha(Theme.warning, 0.5) : isPrimary ? Theme.withAlpha(Theme.primary, 0.42) : Theme.outlineVariant)
                width: root.vertical ? root.controller.compactFaceThickness : Math.min(root.controller.stableSlotMaxLength, face.measuredLength + slot.slotMargin * 2)
                height: root.controller.compactFaceThickness
                Behavior on x {
                    NumberAnimation {
                        duration: Theme.reduceMotion ? 0 : Theme.expressiveDurations.expressiveFastSpatial
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: Theme.expressiveCurves.expressiveFastSpatial
                    }
                }
                Behavior on y {
                    NumberAnimation {
                        duration: Theme.reduceMotion ? 0 : Theme.expressiveDurations.expressiveFastSpatial
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: Theme.expressiveCurves.expressiveFastSpatial
                    }
                }

                StyledButton {
                    id: slotButton
                    anchors.fill: parent
                    anchors.margins: slot.slotMargin
                    padding: 0
                    radius: Math.min(width, height) / 2
                    color: hovered || pressed ? Theme.blend(slot.chipFill, face.foreground, Theme.surfaceTextHover.a) : slot.chipFill
                    border.width: Theme.dividerWidth
                    border.color: hovered || pressed ? Theme.outlineButton : slot.chipBorder
                    Accessible.name: face.activity?.title ?? ""
                    Accessible.description: face.activity?.subtitle ?? ""
                    hoverEnabled: true
                    onPressed: root.controller.hoverOpenTimer.stop()
                    onClicked: root.controller.openStableEntry(face.activity, true)
                    onPressAndHold: root.controller.expandLiveEntry(face.activity, true)

                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.MiddleButton
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.handleMiddleClick(face.activity)
                    }

                    FocusRing {
                        visible: slotButton.visualFocus
                    }

                    contentItem: LiveActivityFace {
                        id: face
                        controller: root.controller
                        activity: slot.entry
                        foreground: root.activityColors && activity?.foreground ? root.controller.roleForeground(activity.foreground) : root.foreground
                        stable: true
                        trackSize: false
                    }
                }
            }
        }
    }
}
