import QtQuick
import qs.Common
import qs.Services

SettingsCard {
    id: root

    required property var store
    property string keyPrefix: "island"
    // A dot has no home layout editor, so its badge row must not follow the notifications group.
    property bool badgeGated: true

    iconName: "notifications"
    title: I18n.tr("Notifications", "island settings: notifications card title")
    settingKey: root.keyPrefix + "Notifications"
    tags: ["island", "notifications", "popup", "badge", "expand", "osd"]

    SettingsToggleRow {
        settingKey: root.keyPrefix + "NotificationPopups"
        tags: ["island", "notifications", "popup", "standard", "bar", "stack", "arrival"]
        text: I18n.tr("Use standard popups", "island settings: show arriving notifications as stacked popups instead of in the island")
        description: I18n.tr("New notifications show as regular popups", "island standard popups toggle description")
        checked: root.store.setting("islandNotificationPopups")
        onToggled: checked => root.store.apply("islandNotificationPopups", checked)
    }

    SettingsToggleRow {
        settingKey: root.keyPrefix + "SystemOsd"
        tags: ["island", "volume", "brightness", "microphone", "caps lock", "power profile", "idle inhibitor", "osd", "level", "standard"]
        text: I18n.tr("Use standard OSDs", "island settings: show volume and brightness changes as the regular on-screen displays instead of in the island")
        checked: !root.store.setting("islandSystemOsd")
        onToggled: checked => root.store.apply("islandSystemOsd", !checked)
    }

    SettingsButtonGroupRow {
        settingKey: root.keyPrefix + "MediaVolumeOsd"
        tags: ["island", "volume", "media", "music", "osd", "inline", "bar", "ring", "replace", "popout", "playing"]
        visible: root.store.setting("islandSystemOsd")
        resetStore: root.store
        resetKeys: ["islandMediaVolumeOsd"]
        text: I18n.tr("Volume", "island settings: volume indicator style while media plays")
        description: I18n.tr("Keep media visible with an inline right-edge indicator while playback is active", "island settings: inline volume style while media plays description")
        model: [I18n.tr("Bar", "island settings: inline volume bar wing option"), I18n.tr("Ring", "island settings: inline volume ring wing option"), I18n.tr("Replace", "island settings: full island volume takeover option"), I18n.tr("Floating")]
        values: ["bar", "ring", "replace", "popout"]
        value: root.store.setting("islandMediaVolumeOsd")
        fallbackValue: "bar"
        onValueSelected: value => root.store.apply("islandMediaVolumeOsd", value)
    }

    SettingsButtonGroupRow {
        settingKey: root.keyPrefix + "VolumeReplaceStyle"
        tags: ["island", "volume", "replace", "compact", "detailed"]
        visible: root.store.setting("islandSystemOsd") && root.store.setting("islandMediaVolumeOsd") === "replace"
        resetStore: root.store
        resetKeys: ["islandVolumeReplaceStyle"]
        text: I18n.tr("Style")
        model: [I18n.tr("Compact", "adjective, dock style option, also notification compact mode toggle"), I18n.tr("Detailed")]
        values: ["compact", "detailed"]
        value: root.store.setting("islandVolumeReplaceStyle") === "compact" ? "compact" : "detailed"
        fallbackValue: "detailed"
        onValueSelected: value => root.store.apply("islandVolumeReplaceStyle", value)
    }

    SettingsToggleRow {
        settingKey: root.keyPrefix + "WorkspaceOsd"
        tags: ["island", "workspace", "switch", "osd"]
        text: I18n.tr("Workspace Switch", "toggle label for workspace change OSD")
        // The switch rides the live activity queue as source "workspace"; without it the regular OSD shows.
        readonly property bool available: root.store.setting("islandActivitiesEnabled") && !(root.store.setting("islandExcludedSources") || []).includes("workspace")
        description: available ? I18n.tr("Show workspace changes in the island instead of the regular OSD", "island settings: workspace OSD toggle description") : I18n.tr("Needs Plugin activities on and the workspace source shown", "island settings: workspace OSD unavailable hint")
        visible: SettingsData.osdWorkspaceEnabled
        enabled: available
        checked: available && root.store.setting("islandWorkspaceOsd")
        onToggled: checked => root.store.apply("islandWorkspaceOsd", checked)
    }

    SettingsToggleRow {
        settingKey: root.keyPrefix + "ChargingPulse"
        tags: ["island", "battery", "charging", "plugged", "power", "pulse"]
        text: I18n.tr("Charging", "island settings: pulse the island when power is connected or removed")
        description: I18n.tr("Show the battery briefly when power is connected or removed", "island settings: charging pulse toggle description")
        visible: root.store.setting("islandSystemOsd") && BatteryService.batteryAvailable
        checked: root.store.setting("islandChargingPulse")
        onToggled: checked => root.store.apply("islandChargingPulse", checked)
    }

    SettingsToggleRow {
        settingKey: root.keyPrefix + "MediaTrackPulse"
        tags: ["island", "media", "track", "song", "change", "playback", "pulse", "osd"]
        text: I18n.tr("Media playback")
        description: I18n.tr("Show track changes briefly in the island", "island settings: media track change pulse toggle description")
        visible: root.store.setting("islandSystemOsd")
        checked: root.store.setting("islandMediaTrackPulse")
        onToggled: checked => root.store.apply("islandMediaTrackPulse", checked)
    }

    SettingsToggleRow {
        settingKey: root.keyPrefix + "BluetoothPulse"
        tags: ["island", "bluetooth", "audio", "headphones", "battery", "connected", "pulse"]
        text: I18n.tr("Bluetooth")
        description: I18n.tr("Show connected audio devices and battery level briefly", "island settings: bluetooth audio connect pulse toggle description")
        visible: root.store.setting("islandSystemOsd") && BluetoothService.available
        checked: root.store.setting("islandBluetoothPulse")
        onToggled: checked => root.store.apply("islandBluetoothPulse", checked)
    }

    SettingsToggleRow {
        settingKey: root.keyPrefix + "LowBatteryPulse"
        tags: ["island", "battery", "low", "power", "warning", "pulse"]
        text: I18n.tr("Low Battery")
        description: I18n.tr("Warn in the island when battery runs low while discharging", "island settings: low battery pulse toggle description")
        visible: root.store.setting("islandSystemOsd") && BatteryService.batteryAvailable
        checked: root.store.setting("islandLowBatteryPulse")
        onToggled: checked => root.store.apply("islandLowBatteryPulse", checked)
    }

    SettingsToggleRow {
        settingKey: root.keyPrefix + "PrivacyPulse"
        tags: ["island", "privacy", "microphone", "camera", "active", "pulse"]
        text: I18n.tr("Privacy")
        description: I18n.tr("Announce briefly when microphone or camera becomes active", "island settings: privacy activation pulse toggle description")
        visible: root.store.setting("islandSystemOsd")
        checked: root.store.setting("islandPrivacyPulse")
        onToggled: checked => root.store.apply("islandPrivacyPulse", checked)
    }

    SettingsButtonGroupRow {
        settingKey: root.keyPrefix + "UsbMode"
        tags: ["island", "usb", "drive", "storage", "mount", "eject", "devices", "notification"]
        visible: root.store.setting("islandActivitiesEnabled")
        resetStore: root.store
        resetKeys: ["islandUsbMode", "islandUsbPopup"]
        text: I18n.tr("Devices")
        description: I18n.tr("Show newly mounted removable drives with open and disconnect actions", "island settings: removable usb drive popup toggle description")
        model: [I18n.tr("Pinned"), I18n.tr("Notification", "island notification face: fallback app name"), I18n.tr("Off")]
        values: ["tile", "notification", "off"]
        value: root.store.setting("islandUsbPopup") === false ? "off" : (root.store.setting("islandUsbMode") || "tile")
        fallbackValue: "tile"
        onValueSelected: value => {
            root.store.apply("islandUsbMode", value);
            root.store.apply("islandUsbPopup", value !== "off");
        }
    }

    SettingsToggleRow {
        settingKey: root.keyPrefix + "VpnPod"
        tags: ["island", "vpn", "tailscale", "network", "connected", "pod"]
        text: I18n.tr("VPN", "virtual private network, widget and page title")
        visible: root.store.setting("islandActivitiesEnabled")
        checked: root.store.setting("islandVpnPod") === true
        onToggled: checked => root.store.apply("islandVpnPod", checked)
    }

    SettingsToggleRow {
        settingKey: root.keyPrefix + "PocketAutoClose"
        tags: ["island", "pocket", "close", "timeout", "idle", "auto"]
        text: I18n.tr("Auto-close")
        checked: root.store.setting("islandPocketAutoClose") !== false
        onToggled: checked => root.store.apply("islandPocketAutoClose", checked)
    }

    SettingsToggleRow {
        settingKey: root.keyPrefix + "RecordingWing"
        tags: ["island", "screen", "sharing", "recording", "capture", "cast"]
        text: I18n.tr("Screen sharing")
        description: I18n.tr("Keep an elapsed timer inside the island edge during screen capture", "island settings: screen recording wing toggle description")
        visible: root.store.setting("islandActivitiesEnabled")
        checked: root.store.setting("islandRecordingWing")
        onToggled: checked => root.store.apply("islandRecordingWing", checked)
    }

    SettingsToggleRow {
        settingKey: root.keyPrefix + "Screenshots"
        tags: ["island", "screenshot", "capture", "preview", "annotate", "shelf"]
        text: I18n.tr("Screenshots")
        description: I18n.tr("Preview captures in the island with drag-out and quick actions", "island settings: screenshot activity toggle description")
        visible: root.store.setting("islandActivitiesEnabled")
        checked: root.store.setting("islandScreenshots") !== false
        onToggled: checked => root.store.apply("islandScreenshots", checked)
    }

    SettingsToggleRow {
        settingKey: root.keyPrefix + "NotificationExpand"
        tags: ["island", "notifications", "expand", "arrival", "size"]
        text: I18n.tr("Expand by default", "island settings: expanded notification toggle")
        checked: root.store.setting("islandNotificationExpand")
        onToggled: checked => root.store.apply("islandNotificationExpand", checked)
    }

    SettingsToggleRow {
        settingKey: root.keyPrefix + "NotificationBadgeClearOnOpen"
        tags: ["island", "home", "notifications", "badge", "unread", "clear", "dismiss", "open"]
        text: I18n.tr("Clear badge on open", "island settings: clear the notification badge when the center opens")
        checked: root.store.setting("islandNotificationBadgeClearOnOpen")
        enabled: !root.badgeGated || SettingsData.islandHomeGroupEnabled(root.store.config, "notifications")
        onToggled: checked => root.store.apply("islandNotificationBadgeClearOnOpen", checked)
    }
}
