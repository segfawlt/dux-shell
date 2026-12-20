pragma Singleton

import QtQuick
import Quickshell
import qs.Common
import qs.Services
import "AutoHideTriggerGeometry.js" as AutoHideTriggerGeometry

Singleton {
    id: root

    property string selectedBarId: "default"
    property string selectedWallpaperScreen: ""
    readonly property string wallpaperScreenName: {
        const screens = Quickshell.screens;
        if (screens.some(screen => screen.name === selectedWallpaperScreen))
            return selectedWallpaperScreen;
        return screens[0]?.name ?? "";
    }
    property string selectedWallpaperFolder: ""
    property bool wallpaperEditLight: SessionData.isLightMode
    readonly property string selectedWallpaperFolderTitle: WallpaperLibraryService.folderName(selectedWallpaperFolder)
    // Which dock the Dock hub pages are editing.
    property string dockHubSelection: ""
    // Set only while the widget settings page is showing a dock-hosted widget; empty means bar-hosted.
    property string selectedDockId: ""
    property string selectedDockWidgetId: ""
    property string selectedDesktopWidgetId: ""
    property string selectedDashCardId: ""
    // "" = new profile
    property string selectedConfigProfileId: ""
    // Kept editor form per profile id ("" = new profile)
    property var configProfileEdits: ({})
    property bool selectedConfigProfileImported: false

    function dropConfigProfileEdits(id) {
        const rest = Object.assign({}, configProfileEdits);
        delete rest[id];
        configProfileEdits = rest;
    }
    property string selectedWidgetSection: ""
    property int selectedWidgetIndex: -1
    property string selectedWidgetTitle: ""
    property string selectedWidgetDescription: ""
    property string selectedWidgetIcon: ""
    // Empty selectedConnectionUuid means a new connection of newConnectionType.
    property string selectedConnectionUuid: ""
    property string selectedConnectionTitle: ""
    property string newConnectionType: ""

    // `where` is a SettingsData.locateBarWidget result.
    function selectBarWidget(widgetId, where) {
        const widget = BarWidgetCatalog.get(widgetId);
        selectedBarId = where.barId;
        selectedWidgetSection = where.section;
        selectedWidgetIndex = where.index;
        selectedDockId = "";
        selectedWidgetTitle = widget?.text ?? widgetId;
        selectedWidgetDescription = widget?.description ?? "";
        selectedWidgetIcon = widget?.icon ?? "widgets";
    }

    function selectConnection(uuid, title, newType) {
        selectedConnectionUuid = uuid ?? "";
        selectedConnectionTitle = title ?? "";
        newConnectionType = newType ?? "";
    }

    // mode: "password", "hidden" or "import"; empty means no pending connect.
    property string wifiConnectMode: ""
    property string wifiConnectSsid: ""
    property var wifiConnectProfile: null
    property string wifiConnectFileName: ""
    property string wifiConnectTitle: ""

    function selectWifiConnect(mode, ssid, profile, fileName) {
        wifiConnectMode = mode ?? "";
        wifiConnectSsid = ssid ?? "";
        wifiConnectProfile = profile ?? null;
        wifiConnectFileName = fileName ?? "";
        if (mode === "hidden")
            wifiConnectTitle = I18n.tr("Connect to Hidden Network");
        else if (mode === "import")
            wifiConnectTitle = profile?.providerName || I18n.tr("Connect to Wi-Fi");
        else
            wifiConnectTitle = I18n.tr("Connect to Wi-Fi");
    }

    property string selectedFcitx5Addon: ""
    property string selectedFcitx5AddonTitle: ""
    property string selectedFcitx5SubAddon: ""
    property string selectedFcitx5SubAddonTitle: ""
    property string selectedFirewallZone: ""
    property string selectedFirewallRuleId: ""
    property string selectedFirewallRuleTitle: ""

    // The dot has its own page, so bar selection never lands on it.
    function normalizeSelectedBar() {
        const config = SettingsData.getBarConfig(selectedBarId);
        if (config && !SettingsData.isDotBarConfig(config))
            return;
        selectedBarId = SettingsData.barConfigs.find(cfg => !SettingsData.isDotBarConfig(cfg))?.id ?? "default";
    }

    Connections {
        target: SettingsData

        function onBarConfigsChanged() {
            root.normalizeSelectedBar();
        }
    }

    property bool triggerPreviewVisible: false
    property bool triggerPreviewActive: false
    property string triggerPreviewKind: ""
    property string triggerPreviewId: ""
    property int triggerPreviewPx: AutoHideTriggerGeometry.DEFAULT_PX
    property string triggerPreviewPreferredScreen: ""
    property var triggerPreviewReported: ({})

    readonly property var _emptyTriggerRect: ({
            "side": "top",
            "x": 0,
            "y": 0,
            "width": 0,
            "height": 0
        })

    readonly property string triggerPreviewScreenName: {
        if (!triggerPreviewVisible)
            return "";
        const config = triggerPreviewKind === "dock" ? SettingsData.getDockConfig(triggerPreviewId) : SettingsData.getBarConfig(triggerPreviewId);
        const covered = config ? ShellLayout.assignedScreens(config).map(screen => screen.name) : [];
        const all = ShellLayout.realScreens.map(screen => screen.name);
        return AutoHideTriggerGeometry.pickPreviewScreen(triggerPreviewPreferredScreen, triggerPreviewReported, covered, all);
    }

    readonly property var triggerPreviewRect: {
        if (!triggerPreviewVisible || !triggerPreviewScreenName)
            return _emptyTriggerRect;
        const screen = ShellLayout.screenForName(triggerPreviewScreenName);
        if (!screen)
            return _emptyTriggerRect;
        const reported = AutoHideTriggerGeometry.hasOwn(triggerPreviewReported, triggerPreviewScreenName) ? triggerPreviewReported[triggerPreviewScreenName] : null;
        if (reported) {
            return AutoHideTriggerGeometry.edgeStripRect({
                screenWidth: screen.width,
                screenHeight: screen.height,
                side: reported.side,
                spanStart: reported.spanStart,
                spanSize: reported.spanSize,
                triggerPx: triggerPreviewPx,
                maxThickness: reported.maxThickness
            });
        }
        const config = triggerPreviewKind === "dock" ? SettingsData.getDockConfig(triggerPreviewId) : SettingsData.getBarConfig(triggerPreviewId);
        const side = AutoHideTriggerGeometry.sideFromPosition(config?.position ?? 0);
        const isVertical = side === "left" || side === "right";
        const fallback = AutoHideTriggerGeometry.fallbackSpan(config, isVertical ? screen.height : screen.width);
        return AutoHideTriggerGeometry.edgeStripRect({
            screenWidth: screen.width,
            screenHeight: screen.height,
            side: side,
            spanStart: fallback.spanStart,
            spanSize: fallback.spanSize,
            triggerPx: triggerPreviewPx,
            maxThickness: AutoHideTriggerGeometry.MAX_PX
        });
    }

    Timer {
        id: triggerPreviewHoldTimer
        interval: Timing.settleSlow
        repeat: false
        onTriggered: root.triggerPreviewActive = false
    }

    Timer {
        id: triggerPreviewUnloadTimer
        interval: Theme.expressiveDurations.expressiveFastEffects + Timing.settleShort
        repeat: false
        onTriggered: {
            if (root.triggerPreviewActive)
                return;
            root.triggerPreviewVisible = false;
            root.triggerPreviewReported = ({});
        }
    }

    onTriggerPreviewActiveChanged: {
        if (!triggerPreviewActive && triggerPreviewVisible)
            triggerPreviewUnloadTimer.restart();
    }

    function previewAutoHideTrigger(kind, targetId, pxValue, preferredScreenName, holding) {
        if (!kind || !targetId)
            return;
        if (triggerPreviewKind !== kind || triggerPreviewId !== targetId)
            triggerPreviewReported = ({});
        triggerPreviewKind = kind;
        triggerPreviewId = targetId;
        triggerPreviewPx = AutoHideTriggerGeometry.normalizePx(pxValue);
        triggerPreviewPreferredScreen = preferredScreenName || CompositorService.getFocusedScreenName() || "";
        triggerPreviewUnloadTimer.stop();
        triggerPreviewVisible = true;
        triggerPreviewActive = true;
        if (holding)
            triggerPreviewHoldTimer.stop();
        else
            triggerPreviewHoldTimer.restart();
    }

    function reportTriggerGeometry(kind, targetId, screenName, side, spanStart, spanSize, maxThickness) {
        if (!triggerPreviewVisible || triggerPreviewKind !== kind || triggerPreviewId !== targetId || !screenName || screenName === "__proto__")
            return;
        const prev = AutoHideTriggerGeometry.hasOwn(triggerPreviewReported, screenName) ? triggerPreviewReported[screenName] : null;
        if (prev && prev.side === side && prev.spanStart === spanStart && prev.spanSize === spanSize && prev.maxThickness === maxThickness)
            return;
        triggerPreviewReported = Object.assign({}, triggerPreviewReported, {
            [screenName]: {
                "side": side,
                "spanStart": spanStart,
                "spanSize": spanSize,
                "maxThickness": maxThickness
            }
        });
    }

    function clearTriggerGeometry(kind, targetId, screenName) {
        if (!screenName || triggerPreviewKind !== kind || triggerPreviewId !== targetId || !AutoHideTriggerGeometry.hasOwn(triggerPreviewReported, screenName))
            return;
        const next = Object.assign({}, triggerPreviewReported);
        delete next[screenName];
        triggerPreviewReported = next;
    }
}
