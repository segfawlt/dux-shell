pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Services
import qs.Modules.OSD
import "../../Common/IslandGoodies.js" as Goodies

QtObject {
    id: root

    required property IslandController controller

    readonly property MediaPlaybackWatcher mediaPlayback: MediaPlaybackWatcher {
        active: root.enabled && (root.mediaTrackPulseEnabled || SettingsData.osdMediaPlaybackEnabled)
        vertical: root.controller.isVertical
        artDecodeSize: Math.max(1, Math.ceil(root.controller.mediaCompactMaxLength * (root.controller.screen?.devicePixelRatio ?? 1)))
        // The media face already shows the track, so a pulse over it would only repeat it.
        onPulse: {
            if (root.controller.activeActivity !== "media")
                root.show("mediaplayback");
        }
        onPlayerLost: root.controller.releaseSystemActivity("mediaplayback")
    }
    property string kind: "volume"
    // Off: system levels and state changes keep their OSDs and only the face's own controls open this activity.
    property bool enabled: true
    onEnabledChanged: {
        if (!root.enabled)
            root.clearVolumeWings();
    }
    property bool chargingPulseEnabled: true
    property bool mediaTrackPulseEnabled: true
    property string mediaVolumeOsdStyle: "bar"
    property bool activitiesEnabled: true
    property string _lastVolumeWingKind: "volume"
    readonly property string volumeWingEntryId: Goodies.driveActivityId("vol-" + (root.controller.screen?.name ?? "default") + "_" + (root.controller.barConfig?.id ?? "island"))
    onMediaVolumeOsdStyleChanged: {
        if (root.mediaVolumeOsdStyle === "replace" || root.mediaVolumeOsdStyle === "popout")
            root.clearVolumeWings();
        else
            IslandActivityService.remove(root.mediaVolumeOsdStyle === "ring" ? "volumepeek-bar" : "volumepeek-ring", root.volumeWingEntryId);
    }
    property bool bluetoothPulseEnabled: true
    property bool lowBatteryPulseEnabled: true
    property bool privacyPulseEnabled: true
    readonly property bool airplaneMode: DMSService.airplaneMode
    property bool _airplaneModeInitialized: false

    onAirplaneModeChanged: {
        if (root.enabled && _airplaneModeInitialized && DMSService.rfkillStateInitialized && SettingsData.osdAirplaneModeEnabled)
            root.show("airplanemode");
    }

    readonly property bool volumeActivity: kind === "volume"
    readonly property bool micActivity: kind === "mic"
    readonly property bool brightnessActivity: kind === "brightness"
    readonly property bool mediaVolumeActivity: kind === "mediavolume"
    readonly property bool levelActivity: volumeActivity || micActivity || brightnessActivity || mediaVolumeActivity
    readonly property var mediaPlayer: MprisController.activePlayer
    readonly property var audio: volumeActivity ? AudioService.sink?.audio : (micActivity ? AudioService.source?.audio : null)
    readonly property bool available: levelActivity ? (brightnessActivity ? BrightnessService.brightnessAvailable : (mediaVolumeActivity ? (mediaPlayer?.volumeSupported ?? false) : !!audio)) : true
    readonly property bool muted: mediaVolumeActivity ? (!!mediaPlayer && (mediaPlayer.volume ?? 0) === 0) : (!!audio && (audio.muted ?? false))
    readonly property bool mutable: volumeActivity || micActivity || mediaVolumeActivity
    readonly property real value: {
        switch (kind) {
        case "volume":
            return AudioService.sinkVolumePercent;
        case "mic":
            return AudioService.sourceVolumePercent;
        case "mediavolume":
            return Math.min(100, Math.round((mediaPlayer?.volume ?? 0) * 100));
        case "brightness":
            BrightnessService.brightnessVersion;
            return BrightnessService.getDeviceBrightness(brightnessDeviceId);
        }
        return 0;
    }
    readonly property string brightnessDeviceId: BrightnessService.screenLeadDevice(controller.screen)
    readonly property var brightnessDevice: BrightnessService.getCurrentDeviceInfoByName(brightnessDeviceId)
    readonly property real maximum: {
        switch (kind) {
        case "volume":
            return AudioService.sinkMaxVolume;
        case "brightness":
            return BrightnessService.brightnessMaximum(brightnessDevice);
        }
        return 100;
    }
    readonly property int minimum: brightnessActivity ? BrightnessService.brightnessMinimum(brightnessDevice) : 0
    readonly property real ratio: maximum > 0 ? Math.max(0, Math.min(1, value / maximum)) : 0
    readonly property string title: {
        switch (kind) {
        case "volume":
            return I18n.tr("Volume", "island system face: volume title");
        case "mic":
            return I18n.tr("Microphone", "island system face: microphone title");
        case "mediavolume":
            return I18n.tr("Media volume", "island system face: media player volume title");
        case "keyboardlayout":
            return KeyboardLayoutService.currentLayout;
        case "inputmethod":
            return Fcitx5Service.currentIMLabel;
        case "audiooutput":
            return I18n.tr("Audio Output", "island system face: audio output title");
        case "brightness":
            return I18n.tr("Brightness", "island system face: brightness title");
        case "capslock":
            return I18n.tr("Caps lock", "island system face: caps lock title");
        case "numlock":
            return I18n.tr("Num lock", "island system face: num lock title");
        case "touchpad":
            return I18n.tr("Touchpad", "island system face: touchpad title");
        case "airplanemode":
            return I18n.tr("Airplane mode", "island system face: airplane mode title");
        case "powerprofile":
            return I18n.tr("Power profile", "island system face: power profile title");
        case "idleinhibitor":
            return I18n.tr("Idle inhibitor", "island system face: idle inhibitor title");
        case "dnd":
            return I18n.tr("Do not disturb");
        case "charging":
            return BatteryService.isPluggedIn ? I18n.tr("Plugged in", "island system face: power connected title") : I18n.tr("Discharging", "island system face: power disconnected title");
        case "bluetooth":
            return root._bluetoothDeviceName || I18n.tr("Bluetooth", "island system face: bluetooth fallback title");
        case "lowbattery":
            return I18n.tr("Low Battery", "island system face: low battery warning title");
        case "privacy":
            return root._privacyKind === "camera" ? I18n.tr("Camera", "island system face: camera active title") : I18n.tr("Microphone", "island system face: microphone active title");
        case "breakreminder":
            return breakLabel(breakRemaining);
        }
        return "";
    }
    readonly property string unit: brightnessActivity ? BrightnessService.brightnessUnit(brightnessDevice) : "%"
    readonly property string displayValue: {
        switch (kind) {
        case "capslock":
            return DMSService.capsLockState ? I18n.tr("On") : I18n.tr("Off");
        case "keyboardlayout":
        case "inputmethod":
            return "";
        case "audiooutput":
            return _audioOutputName;
        case "numlock":
            return DMSService.numLockState ? I18n.tr("On") : I18n.tr("Off");
        case "touchpad":
            return NiriService.touchpadEnabled ? I18n.tr("On") : I18n.tr("Off");
        case "airplanemode":
            return DMSService.airplaneMode ? I18n.tr("On") : I18n.tr("Off");
        case "powerprofile":
            return Theme.getPowerProfileLabel(PowerProfileWatcher.currentProfile);
        case "idleinhibitor":
            return SessionService.idleInhibited ? I18n.tr("On") : I18n.tr("Off");
        case "dnd":
            return SessionData.doNotDisturb ? I18n.tr("On") : I18n.tr("Off");
        case "charging":
        case "lowbattery":
            return root.chargingValue();
        case "bluetooth":
            return Goodies.formatBluetoothDisplay(I18n.tr("Connected", "island system face: bluetooth connected state"), I18n.tr("Disconnected", "island system face: bluetooth disconnected state"), root._bluetoothConnected, root._bluetoothBatteryPct);
        case "privacy":
            return I18n.tr("Active", "island system face: privacy sensor active value");
        }
        return muted ? I18n.tr("Muted", "island system face: muted value label") : Math.round(value) + unit;
    }
    readonly property string iconName: {
        switch (kind) {
        case "volume":
            return AudioService.sinkVolumeIconName;
        case "mic":
            return muted ? "mic_off" : "mic";
        case "mediavolume":
            return muted ? "music_off" : "music_note";
        case "keyboardlayout":
            return "keyboard";
        case "inputmethod":
            return "language";
        case "audiooutput":
            return _audioOutputIcon;
        case "brightness":
            return BrightnessService.brightnessIconName(brightnessDevice, value);
        case "capslock":
            return DMSService.capsLockState ? "shift_lock" : "shift_lock_off";
        case "numlock":
            return "dialpad";
        case "touchpad":
            return NiriService.touchpadEnabled ? "touchpad_mouse" : "touchpad_mouse_off";
        case "airplanemode":
            return DMSService.airplaneMode ? "airplanemode_active" : "airplanemode_inactive";
        case "powerprofile":
            return Theme.getPowerProfileIcon(PowerProfileWatcher.currentProfile);
        case "idleinhibitor":
            return "local_cafe";
        case "dnd":
            return SessionData.doNotDisturb ? "notifications_off" : "notifications";
        case "charging":
        case "lowbattery":
            return BatteryService.getBatteryIcon();
        case "bluetooth":
            return root._bluetoothConnected ? "headphones" : "bluetooth";
        case "privacy":
            return root._privacyKind === "camera" ? "camera_video" : "mic";
        case "breakreminder":
            return BreakReminderService.kind === "long" ? "spa" : "self_improvement";
        }
        return "";
    }
    readonly property string controlCenterSection: {
        switch (kind) {
        case "volume":
        case "mediavolume":
        case "audiooutput":
            return "audioOutput";
        case "brightness":
            return "brightnessSlider_default";
        case "mic":
            return "audioInput";
        case "privacy":
            return PrivacyService.microphoneActive ? "audioInput" : "";
        case "powerprofile":
        case "charging":
        case "lowbattery":
            return "battery";
        case "bluetooth":
            return "bluetooth";
        case "airplanemode":
            return "network";
        case "idleinhibitor":
            return "idleInhibitor";
        case "dnd":
            return "doNotDisturb";
        }
        return "";
    }
    readonly property bool hasQuickToggle: {
        switch (kind) {
        case "dnd":
        case "idleinhibitor":
            return true;
        case "airplanemode":
            return DMSService.rfkillStateInitialized;
        case "privacy":
            return PrivacyService.microphoneActive && !!AudioService.source?.audio;
        case "powerprofile":
            return PowerProfileWatcher.available;
        case "keyboardlayout":
            return KeyboardLayoutService.available;
        }
        return false;
    }
    readonly property bool hasExpandedDetails: root.levelActivity || kind === "mediaplayback" || root.hasQuickToggle || root.controlCenterSection !== "" || Goodies.pocketKindForSystem(kind) !== ""

    function toggleQuickState() {
        switch (kind) {
        case "dnd":
            SessionData.suppressOSDTemporarily();
            SessionData.setDoNotDisturb(!SessionData.doNotDisturb);
            return true;
        case "idleinhibitor":
            SessionData.suppressOSDTemporarily();
            SessionService.toggleIdleInhibit();
            return true;
        case "airplanemode":
            if (!DMSService.rfkillStateInitialized)
                return false;
            SessionData.suppressOSDTemporarily();
            DMSService.toggleAirplaneMode();
            return true;
        case "privacy":
            if (!PrivacyService.microphoneActive || !AudioService.source?.audio)
                return false;
            SessionData.suppressOSDTemporarily();
            AudioService.toggleMicMute();
            return true;
        case "powerprofile":
            if (!PowerProfileWatcher.available)
                return false;
            SessionData.suppressOSDTemporarily();
            return PowerProfileWatcher.cycleProfile();
        case "keyboardlayout":
            if (!KeyboardLayoutService.available)
                return false;
            KeyboardLayoutService.cycle();
            return true;
        }
        return false;
    }

    property string _audioOutputName: ""
    property string _audioOutputIcon: "speaker"

    function chargingValue() {
        const level = Math.round(BatteryService.displayBatteryLevel) + "%";
        const seconds = BatteryService.estimatedSeconds();
        if (!seconds)
            return level;
        return level + " · " + BatteryService.formatTimeRemaining();
    }

    readonly property bool breakActive: controller.activeActivity === "breakreminder"
    property int breakRemaining: 1
    property bool breakRunning: false
    property bool _breakPending: false
    readonly property bool islandExpanded: controller.expanded

    onBreakActiveChanged: {
        if (breakActive)
            kind = "breakreminder";
    }

    onIslandExpandedChanged: {
        if (islandExpanded || !_breakPending || !breakRunning)
            return;
        updateBreakRemaining();
        _breakPending = !show("breakreminder");
    }

    function breakLabel(seconds) {
        const lead = I18n.duration(seconds);
        if (BreakReminderService.kind === "long")
            return I18n.tr("Long break in %1", "break reminder heads-up, %1 is a duration like 5 seconds").arg(lead);
        return I18n.tr("Short break in %1", "break reminder heads-up, %1 is a duration like 5 seconds").arg(lead);
    }

    function updateBreakRemaining() {
        const left = BreakReminderService.warningEndsAt - Date.now();
        if (left <= 0) {
            releaseBreak();
            return;
        }
        breakRemaining = Math.ceil(left / 1000);
    }

    function releaseBreak() {
        breakRunning = false;
        _breakPending = false;
        controller.releaseSystemActivity("breakreminder");
    }

    function snoozeBreak() {
        BreakReminderService.snooze();
        releaseBreak();
    }

    function skipBreak() {
        BreakReminderService.skip();
        releaseBreak();
    }

    property Timer breakCountdown: Timer {
        interval: 250
        repeat: true
        running: root.breakRunning
        onTriggered: root.updateBreakRemaining()
    }

    property Connections breakConnection: Connections {
        target: BreakReminderService
        enabled: root.enabled && SettingsData.osdBreakReminderEnabled

        function onWarningShown() {
            root.breakRunning = true;
            root.updateBreakRemaining();
            if (root.breakRunning)
                root._breakPending = !root.show("breakreminder");
        }

        function onWarningDismissed() {
            root.releaseBreak();
        }
    }

    function clearVolumeWings() {
        IslandActivityService.remove("volumepeek-bar", root.volumeWingEntryId);
        IslandActivityService.remove("volumepeek-ring", root.volumeWingEntryId);
    }

    function showVolumePulse(activityKind) {
        if (!root.enabled || SessionData.suppressOSD)
            return false;
        const style = root.mediaVolumeOsdStyle;
        if (style === "popout") {
            root.clearVolumeWings();
            return false;
        }
        const source = style === "ring" ? "volumepeek-ring" : "volumepeek-bar";
        const excluded = root.controller.presentationSession?.excludedSources ?? [];
        const inlineWing = Goodies.shouldUseInlineVolumeWing(style, {
            activitiesEnabled: root.activitiesEnabled && !excluded.includes(source),
            slotLimit: root.controller.presentationSession?.slotLimit ?? 0,
            dotMode: root.controller.dotMode,
            expanded: root.controller.expanded,
            activeActivity: root.controller.activeActivity,
            mediaAvailable: root.controller.mediaAvailable,
            mediaPlaying: MprisController.activePlayer?.isPlaying ?? false
        });
        if (!inlineWing) {
            root.clearVolumeWings();
            return root.show(activityKind);
        }
        let icon = "";
        let ratio = 0;
        let title = "";
        if (activityKind === "mediavolume") {
            const player = root.mediaPlayer;
            const volPct = Math.min(100, Math.round((player?.volume ?? 0) * 100));
            const isMuted = !!player && (player.volume ?? 0) === 0;
            icon = isMuted ? "music_off" : "music_note";
            ratio = Math.max(0, Math.min(1, volPct / 100));
            title = isMuted ? I18n.tr("Muted", "island system face: muted value label") : volPct + "%";
        } else {
            const sinkAudio = AudioService.sink?.audio;
            const volPct = Math.round(AudioService.sinkVolumePercent);
            const maxVol = Math.max(1, AudioService.sinkMaxVolume);
            const isMuted = !!sinkAudio && (sinkAudio.muted ?? false);
            icon = AudioService.sinkVolumeIconName;
            ratio = isMuted ? 0 : Math.max(0, Math.min(1, volPct / maxVol));
            title = isMuted ? I18n.tr("Muted", "island system face: muted value label") : volPct + "%";
        }
        const wing = Goodies.volumeWingPayload(style, {
            ttl: root.controller.transientTimeout,
            icon: icon,
            title: title,
            ratio: ratio,
            screen: root.controller.screen?.name ?? "",
            barId: root.controller.barConfig?.id ?? ""
        });
        IslandActivityService.remove(wing.source === "volumepeek-ring" ? "volumepeek-bar" : "volumepeek-ring", root.volumeWingEntryId);
        root._lastVolumeWingKind = activityKind;
        if (IslandActivityService.publish(wing.source, root.volumeWingEntryId, wing.payload)) {
            if ((root.controller.presentationSession?.stableEntries ?? []).some(entry => entry.source === wing.source && entry.id === root.volumeWingEntryId))
                return true;
            root.clearVolumeWings();
        }
        return root.show(activityKind);
    }

    function show(activityKind) {
        if (!enabled || SessionData.suppressOSD)
            return false;
        return open(activityKind);
    }

    function open(activityKind) {
        if (!controller.canRequestSystemActivity(activityKind))
            return false;
        if (activityKind === "volume" || activityKind === "mediavolume")
            root.clearVolumeWings();
        const previousKind = kind;
        kind = activityKind;
        if (!controller.requestSystemActivity(activityKind)) {
            kind = previousKind;
            return false;
        }
        return true;
    }

    function setRatio(nextRatio) {
        const clampedRatio = Math.max(0, Math.min(1, nextRatio));
        SessionData.suppressOSDTemporarily();
        switch (kind) {
        case "volume":
            AudioService.setVolume(Math.round(clampedRatio * maximum));
            return;
        case "mic":
            AudioService.setMicVolume(Math.round(clampedRatio * maximum));
            return;
        case "mediavolume":
            if (mediaPlayer)
                mediaPlayer.volume = clampedRatio;
            return;
        case "brightness":
            BrightnessService.setGroupBrightness(Math.round(clampedRatio * maximum), BrightnessService.screenTargets(controller.screen), true);
            return;
        }
    }

    function step(direction) {
        if (!available || !direction)
            return;
        SessionData.suppressOSDTemporarily();
        switch (kind) {
        case "volume":
            AudioService.setVolume(Math.max(0, Math.min(maximum, Math.round(value + direction * AudioService.wheelVolumeStep))));
            return;
        case "mic":
            AudioService.setMicVolume(Math.max(0, Math.min(maximum, Math.round(value + direction * AudioService.wheelVolumeStep))));
            return;
        case "mediavolume":
            if (mediaPlayer)
                mediaPlayer.volume = Math.max(0, Math.min(1, (mediaPlayer.volume ?? 0) + direction * (AudioService.wheelVolumeStep / 100)));
            return;
        case "brightness":
            BrightnessService.setGroupBrightness(Math.max(minimum, Math.min(maximum, Math.round(value + direction * 5))), BrightnessService.screenTargets(controller.screen), true);
            return;
        }
    }

    function toggleMute() {
        if (!mutable || !available)
            return;
        SessionData.suppressOSDTemporarily();
        if (mediaVolumeActivity) {
            if (mediaPlayer.volume > 0) {
                _mediaUnmuteVolume = mediaPlayer.volume;
                mediaPlayer.volume = 0;
                return;
            }
            mediaPlayer.volume = _mediaUnmuteVolume;
            return;
        }
        if (micActivity) {
            AudioService.toggleMicMute();
            return;
        }
        AudioService.toggleMute();
    }

    property Connections audioConnection: Connections {
        target: AudioService.sink?.audio ?? null
        enabled: root.enabled

        function onVolumeChanged() {
            if (SettingsData.osdVolumeEnabled)
                root.showVolumePulse("volume");
        }

        function onMutedChanged() {
            if (SettingsData.osdVolumeEnabled)
                root.showVolumePulse("volume");
        }
    }

    property Connections micConnection: Connections {
        target: AudioService.source?.audio ?? null
        enabled: root.enabled

        function onMutedChanged() {
            if (SettingsData.osdMicMuteEnabled)
                root.show("mic");
        }
    }

    property Connections micServiceConnection: Connections {
        target: AudioService
        enabled: root.enabled

        function onMicVolumeChanged() {
            if (SettingsData.osdMicVolumeEnabled)
                root.show("mic");
        }
    }

    property bool _mediaPlayerSettling: false
    property real _mediaUnmuteVolume: 1

    onMediaPlayerChanged: {
        _mediaUnmuteVolume = 1;
        if (!enabled)
            return;
        _mediaPlayerSettling = true;
        mediaPlayerSettleTimer.restart();
    }

    property Timer mediaPlayerSettleTimer: Timer {
        interval: Timing.hold
        onTriggered: root._mediaPlayerSettling = false
    }

    property Connections mediaVolumeConnection: Connections {
        target: root.mediaPlayer
        enabled: root.enabled && SettingsData.osdMediaVolumeEnabled

        function onVolumeChanged() {
            if (root.mediaPlayer?.volumeSupported && !root._mediaPlayerSettling)
                root.showVolumePulse("mediavolume");
        }
    }

    property Connections volumeWingActionConnection: Connections {
        target: IslandActivityService
        enabled: root.enabled

        function onActionInvoked(source, id, action) {
            if ((source !== "volumepeek-bar" && source !== "volumepeek-ring") || id !== root.volumeWingEntryId || action !== "expand")
                return;
            if (root.controller.inputSuspended)
                return;
            root.clearVolumeWings();
            root.kind = root._lastVolumeWingKind || "volume";
            root.controller.openPocket("audioOutput", {
                requestKeyboardFocus: true,
                diveSection: "audioOutput"
            });
        }
    }

    readonly property string watchedLayout: enabled && SettingsData.osdKeyboardLayoutEnabled && KeyboardLayoutService.layoutKnown ? KeyboardLayoutService.currentLayout : ""
    property string _seenLayout: ""

    onWatchedLayoutChanged: {
        if (_seenLayout !== "" && watchedLayout !== "")
            show("keyboardlayout");
        _seenLayout = watchedLayout;
    }

    readonly property string watchedInputMethod: enabled && SettingsData.osdInputMethodEnabled && Fcitx5Service.currentIMLabel !== "" ? Fcitx5Service.currentIM : ""
    property string _seenInputMethod: ""

    onWatchedInputMethodChanged: {
        if (_seenInputMethod !== "" && watchedInputMethod !== "")
            show("inputmethod");
        _seenInputMethod = watchedInputMethod;
    }

    readonly property bool consumesLayout: enabled && SettingsData.osdKeyboardLayoutEnabled && KeyboardLayoutService.available
    readonly property bool consumesInputMethod: enabled && SettingsData.osdInputMethodEnabled && Fcitx5Service.available
    property bool _layoutConsumed: false
    property bool _inputMethodConsumed: false

    function syncLayoutRef(wanted) {
        if (wanted === _layoutConsumed)
            return;
        _layoutConsumed = wanted;
        KeyboardLayoutService.consumers += wanted ? 1 : -1;
    }

    function syncInputMethodRef(wanted) {
        if (wanted === _inputMethodConsumed)
            return;
        _inputMethodConsumed = wanted;
        Fcitx5Service.consumers += wanted ? 1 : -1;
    }

    onConsumesLayoutChanged: syncLayoutRef(consumesLayout)
    onConsumesInputMethodChanged: syncInputMethodRef(consumesInputMethod)

    Component.onDestruction: {
        root.clearVolumeWings();
        syncLayoutRef(false);
        syncInputMethodRef(false);
    }

    property Connections audioOutputConnection: Connections {
        target: AudioService
        enabled: root.enabled && SettingsData.osdAudioOutputEnabled

        function onAudioOutputCycled(deviceName, deviceIcon) {
            root._audioOutputName = deviceName;
            root._audioOutputIcon = deviceIcon;
            root.show("audiooutput");
        }
    }

    property Connections brightnessConnection: Connections {
        target: BrightnessService
        enabled: root.enabled

        function onBrightnessChanged(showOsd, deviceIds) {
            if (showOsd && SettingsData.osdBrightnessEnabled && BrightnessService.screenShowsOsd(root.controller.screen, deviceIds))
                root.show("brightness");
        }
    }

    property Connections capsLockConnection: Connections {
        target: DMSService
        enabled: root.enabled

        function onCapsLockStateChanged() {
            if (SettingsData.osdCapsLockEnabled)
                root.show("capslock");
        }
    }

    property Connections numLockConnection: Connections {
        target: DMSService
        enabled: root.enabled

        function onNumLockStateChanged() {
            if (SettingsData.osdNumLockEnabled && DMSService.evdevStateInitialized)
                root.show("numlock");
        }
    }

    property Connections touchpadConnection: Connections {
        target: NiriService
        enabled: root.enabled && CompositorService.isNiri

        function onTouchpadToggled() {
            if (SettingsData.osdTouchpadEnabled)
                root.show("touchpad");
        }
    }

    property Connections powerProfileConnection: Connections {
        target: PowerProfileWatcher
        enabled: root.enabled

        function onProfileChanged() {
            if (SettingsData.osdPowerProfileEnabled)
                root.show("powerprofile");
        }
    }

    property Connections idleInhibitorConnection: Connections {
        target: SessionService
        enabled: root.enabled

        function onInhibitorChanged() {
            if (SettingsData.osdIdleInhibitorEnabled)
                root.show("idleinhibitor");
        }
    }

    property Connections dndConnection: Connections {
        target: SessionData
        enabled: root.enabled

        function onDoNotDisturbChanged() {
            if (SettingsData.osdDoNotDisturbEnabled)
                root.show("dnd");
        }
    }

    property Connections batteryConnection: Connections {
        target: BatteryService
        enabled: root.enabled

        function onIsPluggedInChanged() {
            if (root.chargingPulseEnabled && BatteryService.batteryAvailable)
                root.show("charging");
        }
    }

    property var _seenBluetoothDevices: null
    property string _bluetoothDeviceName: ""
    property bool _bluetoothConnected: false
    property int _bluetoothBatteryPct: -1
    readonly property string watchedBluetoothAudio: {
        if (!root.enabled || !root.bluetoothPulseEnabled || !BluetoothService.available || !BluetoothService.devices)
            return "";
        const list = BluetoothService.devices.values || [];
        const snap = [];
        for (let i = 0; i < list.length; i++) {
            const dev = list[i];
            if (!dev)
                continue;
            snap.push({
                address: dev.address || "",
                name: dev.name || "",
                alias: dev.alias || "",
                connected: Boolean(dev.connected),
                isAudio: BluetoothService.isAudioDevice(dev),
                batteryAvailable: Boolean(dev.batteryAvailable),
                battery: Number(dev.battery) || 0
            });
        }
        return JSON.stringify(snap);
    }

    onWatchedBluetoothAudioChanged: {
        if (!root.watchedBluetoothAudio) {
            root._seenBluetoothDevices = null;
            return;
        }
        let parsed = [];
        try {
            parsed = JSON.parse(root.watchedBluetoothAudio);
        } catch (_err) {
            return;
        }
        const diff = Goodies.diffBluetoothAudioDevices(root._seenBluetoothDevices, parsed);
        root._seenBluetoothDevices = diff.nextMap;
        if (diff.event) {
            root._bluetoothDeviceName = diff.event.name;
            root._bluetoothConnected = diff.event.connected;
            root._bluetoothBatteryPct = diff.event.batteryPct;
            root.show("bluetooth");
        }
    }

    property bool _lowBatteryInitialized: false
    property bool _wasLowDischarging: false
    readonly property bool watchedLowBattery: root.enabled && root.lowBatteryPulseEnabled && BatteryService.batteryAvailable && BatteryService.isLowBattery && !BatteryService.isCharging

    onWatchedLowBatteryChanged: {
        if (!root._lowBatteryInitialized) {
            root._wasLowDischarging = root.watchedLowBattery;
            return;
        }
        const check = Goodies.shouldPulseLowBattery(root._wasLowDischarging, root.enabled && root.lowBatteryPulseEnabled && BatteryService.batteryAvailable, BatteryService.isLowBattery, BatteryService.isCharging);
        root._wasLowDischarging = check.active;
        if (check.pulse)
            root.show("lowbattery");
    }

    property Ref privacyRef: Ref {
        service: PrivacyService
        active: root.enabled && root.privacyPulseEnabled
    }
    property var _seenPrivacyState: null
    property string _privacyKind: "mic"
    readonly property string watchedPrivacyState: root.enabled && root.privacyPulseEnabled ? (PrivacyService.microphoneActive ? "1" : "0") + ":" + (PrivacyService.cameraActive ? "1" : "0") : ""

    onWatchedPrivacyStateChanged: {
        if (!root.watchedPrivacyState) {
            root._seenPrivacyState = null;
            return;
        }
        const diff = Goodies.diffPrivacyActivation(root._seenPrivacyState, {
            mic: PrivacyService.microphoneActive,
            camera: PrivacyService.cameraActive
        });
        root._seenPrivacyState = diff.nextState;
        if (diff.activated) {
            root._privacyKind = diff.activated;
            root.show("privacy");
        }
    }

    Component.onCompleted: {
        _airplaneModeInitialized = true;
        _lowBatteryInitialized = true;
        _wasLowDischarging = watchedLowBattery;
        _seenLayout = watchedLayout;
        _seenInputMethod = watchedInputMethod;
        if (watchedBluetoothAudio && _seenBluetoothDevices === null) {
            try {
                _seenBluetoothDevices = Goodies.diffBluetoothAudioDevices(null, JSON.parse(watchedBluetoothAudio)).nextMap;
            } catch (_err) {
                _seenBluetoothDevices = null;
            }
        }
        if (watchedPrivacyState && _seenPrivacyState === null)
            _seenPrivacyState = Goodies.diffPrivacyActivation(null, {
                mic: PrivacyService.microphoneActive,
                camera: PrivacyService.cameraActive
            }).nextState;
        syncLayoutRef(consumesLayout);
        syncInputMethodRef(consumesInputMethod);
    }
}
