pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.Services
import qs.DCommon.Widgets

RowLayout {
    id: root

    property var node: null
    property bool useCustomControl: false
    property real customVolume: 0
    property bool customMuted: false
    property real customMaxVolume: 100
    property string label: node ? AudioService.displayName(node) : ""
    property color contentColor: Theme.onSelectedContainer
    property color rowColor: Theme.selectedContainer
    property color insetColor: Theme.onPrimary
    property color focusRingColor: MediaAccentService.focusRing
    readonly property var focusTargets: [muteButton, volumeSlider]
    // A host that cycles its own focus takes Tab from the slider before Qt's window wide tab chain does.
    property bool hostCyclesFocus: false

    signal cycleFocusRequested(bool backwards)
    signal volumeEdited(real volume)
    signal muteToggled()

    function handleTab(event, backwards) {
        event.accepted = hostCyclesFocus;
        if (event.accepted)
            cycleFocusRequested(backwards);
    }

    spacing: Theme.spacingS

    DActionButton {
        id: muteButton
        focusRingColor: root.focusRingColor
        buttonSize: Theme.iconButtonSize
        iconName: volumeSlider.volumeIcon
        iconColor: root.contentColor
        Accessible.name: volumeSlider.muteLabel
        onClicked: volumeSlider.muteRequested()
        Keys.onTabPressed: event => root.handleTab(event, false)
        Keys.onBacktabPressed: event => root.handleTab(event, true)
    }

    MediaVolumeSlider {
        id: volumeSlider
        Layout.fillWidth: true
        size: "xs"
        insetIcon: ""
        volume: root.useCustomControl ? root.customVolume : AudioService.getNodeVolume(root.node)
        muted: root.useCustomControl ? root.customMuted : (root.node?.audio?.muted ?? false)
        maximumVolume: root.useCustomControl ? root.customMaxVolume : AudioService.getMaxVolumePercent(root.node)
        fillColor: root.contentColor
        fillTextColor: root.rowColor
        trackColor: root.insetColor
        trackTextColor: root.contentColor
        focusRingColor: root.focusRingColor
        Accessible.name: I18n.tr("Volume") + ": " + root.label
        Keys.onTabPressed: event => root.handleTab(event, false)
        Keys.onBacktabPressed: event => root.handleTab(event, true)
        onVolumeChangedByUser: volume => {
            if (root.useCustomControl) {
                root.volumeEdited(volume);
                return;
            }
            const audio = root.node?.audio;
            if (!audio)
                return;
            SessionData.suppressOSDTemporarily();
            AudioService.setNodeVolume(root.node, volume);
            if (volume > 0)
                audio.muted = false;
        }
        onMuteRequested: {
            if (root.useCustomControl) {
                root.muteToggled();
                return;
            }
            const audio = root.node?.audio;
            if (!audio)
                return;
            SessionData.suppressOSDTemporarily();
            audio.muted = !audio.muted;
        }
    }
}
