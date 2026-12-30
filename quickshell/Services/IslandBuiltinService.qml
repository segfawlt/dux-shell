pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.Common
import qs.Services
import "../Common/IslandGoodies.js" as Goodies

Singleton {
    id: root

    readonly property var log: Log.scoped("IslandBuiltinService")

    property int refCount: 0
    property var _hostFeatures: ({})

    readonly property bool recordingWanted: root.refCount > 0 && Object.keys(root._hostFeatures).some(key => root._hostFeatures[key]?.recording === true)
    readonly property bool usbWanted: root.refCount > 0 && Object.keys(root._hostFeatures).some(key => (root._hostFeatures[key]?.usbMode ?? "off") !== "off")
    readonly property bool usbPersistent: root.refCount > 0 && Object.keys(root._hostFeatures).some(key => root._hostFeatures[key]?.usbMode === "tile")
    readonly property bool privacyWanted: root.refCount > 0 && Object.keys(root._hostFeatures).some(key => root._hostFeatures[key]?.privacy === true)
    readonly property bool vpnWanted: root.refCount > 0 && Object.keys(root._hostFeatures).some(key => root._hostFeatures[key]?.vpn === true)
    readonly property bool nmVpnActive: root.vpnWanted && DMSNetworkService.vpnAvailable && DMSNetworkService.connected && DMSNetworkService.activeState === "activated"
    readonly property bool tailscaleVpnActive: root.vpnWanted && TailscaleService.available && TailscaleService.connected
    readonly property string vpnPodTitle: root.nmVpnActive ? (DMSNetworkService.activeNames?.[0] || I18n.tr("VPN", "virtual private network, widget and page title")) : (root.tailscaleVpnActive ? (TailscaleService.tailnetName || I18n.tr("Tailscale", "Tailscale mesh VPN widget title")) : "")
    readonly property string vpnPodState: (root.nmVpnActive || root.tailscaleVpnActive) ? (root.nmVpnActive ? "nm:" : "ts:") + root.vpnPodTitle : ""
    readonly property bool privacyMicActive: root.privacyWanted && PrivacyService.microphoneActive
    readonly property bool privacyCamActive: root.privacyWanted && PrivacyService.cameraActive
    readonly property bool privacyMicMuted: root.privacyMicActive && (!AudioService.source?.audio || AudioService.source.audio.muted || AudioService.source.audio.volume === 0)
    readonly property bool privacyMicActionMuted: root.privacyMicActive && !!(AudioService.source?.audio?.muted)
    readonly property string privacyPodState: root.privacyMicActive || root.privacyCamActive ? (root.privacyCamActive ? "1" : "0") + ":" + (root.privacyMicActive ? "1" : "0") + ":" + (root.privacyMicMuted ? "1" : "0") + ":" + (root.privacyMicActionMuted ? "1" : "0") : ""

    property real _recordingStartedAtMs: 0
    property bool _recordingDismissed: false
    readonly property bool screensharingActive: root.recordingWanted && PrivacyService.screensharingActive
    readonly property bool recordingWingActive: root.screensharingActive && !root._recordingDismissed

    property var _timers: []
    property int _nextTimerSeq: 1
    property var shelfItems: []
    property int _nextShelfSeq: 1
    property var markupOpener: null
    property var _screenshots: ({})
    property var _recentNiriClaims: ({})
    property var _suppressedNiriPaths: ({})
    property string _incomingScreenshotPreview: ""
    property string _publishingScreenshotId: ""

    readonly property string udisksService: "org.freedesktop.UDisks2"
    readonly property string udisksPath: "/org/freedesktop/UDisks2"
    readonly property string objectManagerIface: "org.freedesktop.DBus.ObjectManager"
    readonly property string propertiesIface: "org.freedesktop.DBus.Properties"
    readonly property string filesystemIface: "org.freedesktop.UDisks2.Filesystem"
    readonly property string blockIface: "org.freedesktop.UDisks2.Block"
    readonly property bool usbMonitoringWanted: root.usbWanted && DMSService.isConnected && DMSService.capabilities.includes("dbus")
    property bool _udisksSubscribed: false
    property var _udisksSubscriptionIds: []
    property var _knownMounts: null

    function setHostFeatures(hostKey, recordingEnabled, usbModeOrBool, privacyEnabled = true, vpnEnabled = false, screenshotsEnabled = true, owner = null) {
        if (!hostKey)
            return;
        const nextRecording = recordingEnabled === true;
        const nextUsbMode = usbModeOrBool === "notification" ? "notification" : (usbModeOrBool === true || usbModeOrBool === "tile" ? "tile" : "off");
        const nextPrivacy = privacyEnabled === true;
        const nextVpn = vpnEnabled === true;
        const nextScreenshots = screenshotsEnabled === true;
        const existing = root._hostFeatures[hostKey];
        if (existing && existing.owner === owner && existing.recording === nextRecording && existing.usbMode === nextUsbMode && existing.privacy === nextPrivacy && existing.vpn === nextVpn && existing.screenshots === nextScreenshots)
            return;
        const next = Object.assign({}, root._hostFeatures);
        next[hostKey] = {
            owner: owner,
            recording: nextRecording,
            usbMode: nextUsbMode,
            privacy: nextPrivacy,
            vpn: nextVpn,
            screenshots: nextScreenshots
        };
        root._hostFeatures = next;
    }

    onVpnPodStateChanged: root.syncVpnPod()
    onUsbPersistentChanged: {
        if (!root._udisksSubscribed || !root._knownMounts)
            return;
        IslandActivityService.clearSource("drive");
        if (!root.usbPersistent)
            return;
        const paths = Object.keys(root._knownMounts);
        for (let i = 0; i < paths.length; i++)
            root.publishDriveMount(root._knownMounts[paths[i]], false);
    }

    function syncVpnPod() {
        if (!root.vpnPodState) {
            IslandActivityService.remove("vpn", "active");
            return;
        }
        IslandActivityService.publish("vpn", "active", {
            category: "system",
            position: "left",
            persistent: true,
            dismissible: true,
            announce: false,
            compact: "label",
            stableCompact: "icon",
            icon: "vpn_lock",
            title: root.vpnPodTitle,
            subtitle: I18n.tr("Connected"),
            actions: [
                {
                    id: "disconnect",
                    label: I18n.tr("Disconnect"),
                    role: "destructive"
                }
            ]
        });
    }

    onPrivacyPodStateChanged: root.syncPrivacyPod()

    function syncPrivacyPod() {
        const payload = Goodies.privacyPodPayload(root.privacyMicActive, root.privacyMicMuted, root.privacyCamActive, {
            cameraTitle: I18n.tr("Camera"),
            micTitle: I18n.tr("Microphone"),
            bothTitle: I18n.tr("Camera") + " · " + I18n.tr("Microphone"),
            bothMutedTitle: I18n.tr("Camera") + " · " + I18n.tr("Muted"),
            mutedTitle: I18n.tr("Muted"),
            activeText: I18n.tr("Active"),
            muteText: I18n.tr("Mute"),
            unmuteText: I18n.tr("Unmute"),
            actionMuted: root.privacyMicActionMuted
        });
        if (!payload) {
            IslandActivityService.remove("privacy", "sensors");
            return;
        }
        IslandActivityService.publish("privacy", "sensors", payload);
    }

    function clearHostFeatures(hostKey, owner = null) {
        if (!hostKey || !root._hostFeatures[hostKey] || (owner !== null && root._hostFeatures[hostKey].owner !== owner))
            return;
        const next = Object.assign({}, root._hostFeatures);
        delete next[hostKey];
        root._hostFeatures = next;
    }

    onScreensharingActiveChanged: {
        if (root.screensharingActive) {
            root._recordingDismissed = false;
            root._recordingStartedAtMs = Date.now();
            root.publishRecording(true);
        } else {
            root._recordingDismissed = false;
            root._recordingStartedAtMs = 0;
            IslandActivityService.remove("recording", "screencast");
        }
    }

    function captureSummary() {
        const names = [];
        if (CompositorService.isNiri) {
            for (const cast of NiriService.casts || []) {
                if (!cast?.is_active)
                    continue;
                const label = String(cast.target?.window?.app_id || cast.target?.window?.title || cast.target?.output || "").trim();
                if (label && names.indexOf(label) < 0)
                    names.push(label);
            }
        }
        if (AudioService.pipewireReady) {
            for (const node of AudioService.pipewireNodes || []) {
                if (!node?.ready)
                    continue;
                const cls = node.properties?.["media.class"] || "";
                if (cls !== "Stream/Output/Video" && cls !== "Video/Source" && cls !== "Stream/Input/Audio")
                    continue;
                if (!PrivacyService.looksLikeScreencast(node))
                    continue;
                const app = String(node.properties?.["application.name"] || node.properties?.["media.name"] || node.name || "").trim();
                if (app && names.indexOf(app) < 0)
                    names.push(app);
            }
        }
        return names.slice(0, 3).join(" · ");
    }

    function publishRecording(announce) {
        if (!root.recordingWingActive)
            return;
        const elapsed = Math.max(0, Math.floor((Date.now() - root._recordingStartedAtMs) / 1000));
        IslandActivityService.publish("recording", "screencast", Goodies.recordingPayload(elapsed, announce === true, I18n.tr("Record", "island recording wing compact prefix"), I18n.tr("Hide"), root.captureSummary()));
    }

    function _timerLabels() {
        return {
            fallbackTitle: I18n.tr("Duration", "island timer fallback title"),
            completedText: I18n.tr("Completed", "island timer finished subtitle"),
            addMinuteText: "+1m",
            stopText: I18n.tr("Stop", "island timer stop action"),
            dismissText: I18n.tr("Dismiss", "island timer dismiss action")
        };
    }

    function startTimer(rawSeconds, rawLabel) {
        const secs = Math.min(86400, Math.floor(Number(rawSeconds)));
        if (!Number.isFinite(secs) || secs <= 0)
            return "INVALID_DURATION";
        const id = "t" + (root._nextTimerSeq++);
        const label = String(rawLabel || "").trim();
        const now = Date.now();
        const entry = {
            id: id,
            label: label,
            totalSeconds: secs,
            endsAtMs: now + secs * 1000
        };
        root._timers = root._timers.concat([entry]);
        IslandActivityService.publish("timer", id, Goodies.timerPayload({
            id: id,
            label: label,
            totalSeconds: secs,
            remainingSeconds: secs,
            completed: false
        }, true, root._timerLabels()));
        return "TIMER_STARTED:" + id;
    }

    function addTimerSeconds(rawSeconds, targetId) {
        const delta = Math.floor(Number(rawSeconds));
        if (!Number.isFinite(delta) || delta === 0)
            return "INVALID_DURATION";
        const target = targetId ? root._timers.find(t => t.id === targetId) : root._timers[root._timers.length - 1];
        if (!target)
            return "TIMER_NOT_FOUND";
        const now = Date.now();
        const currentRem = Math.max(0, Math.ceil((target.endsAtMs - now) / 1000));
        const nextRem = Math.min(86400, currentRem + delta);
        if (nextRem <= 0)
            return root.cancelTimer(target.id);
        const nextTotal = Math.max(nextRem, target.totalSeconds + (delta > 0 ? delta : 0));
        const nextEntry = {
            id: target.id,
            label: target.label,
            totalSeconds: nextTotal,
            endsAtMs: now + nextRem * 1000
        };
        root._timers = root._timers.map(t => t.id === target.id ? nextEntry : t);
        IslandActivityService.publish("timer", target.id, Goodies.timerPayload({
            id: target.id,
            label: target.label,
            totalSeconds: nextTotal,
            remainingSeconds: nextRem,
            completed: false
        }, false, root._timerLabels()));
        return "TIMER_UPDATED:" + target.id;
    }

    function cancelTimer(targetId) {
        const target = targetId ? root._timers.find(t => t.id === targetId) : root._timers[root._timers.length - 1];
        if (!target)
            return "TIMER_NOT_FOUND";
        root._timers = root._timers.filter(t => t.id !== target.id);
        IslandActivityService.remove("timer", target.id);
        return "TIMER_CANCELED:" + target.id;
    }

    function clearTimers() {
        const existing = root._timers.slice();
        root._timers = [];
        for (const t of existing)
            IslandActivityService.remove("timer", t.id);
        return "TIMERS_CLEARED";
    }

    function addShelfDrop(urls, text) {
        const res = Goodies.normalizeShelfDrop({
            urls: urls,
            text: text
        }, root.shelfItems, root._nextShelfSeq);
        root._nextShelfSeq = res.nextSeq;
        if (res.addedCount > 0)
            root.shelfItems = res.items;
        return res.addedCount;
    }

    function addShelfFile(rawPath) {
        const cleaned = String(rawPath || "").trim();
        if (!cleaned)
            return "INVALID_PATH";
        const uri = /^file:\/\//i.test(cleaned) ? cleaned : Goodies.fileUrlForPath(cleaned);
        if (!uri)
            return "INVALID_PATH";
        const added = root.addShelfDrop([uri], "");
        return added > 0 ? "SHELF_ADDED:" + (root.shelfItems[0]?.id ?? "") : "SHELF_SKIPPED";
    }

    function removeShelfItem(id) {
        const next = root.shelfItems.filter(item => item.id !== id);
        if (next.length === root.shelfItems.length)
            return "SHELF_NOT_FOUND";
        root.shelfItems = next;
        return "SHELF_REMOVED:" + id;
    }

    function clearShelf() {
        if (root.shelfItems.length === 0)
            return "SHELF_EMPTY";
        root.shelfItems = [];
        return "SHELF_CLEARED";
    }

    function tickTimers() {
        const now = Date.now();
        const survivors = [];
        const completed = [];
        const labels = root._timerLabels();
        for (const t of root._timers) {
            const rem = Math.ceil((t.endsAtMs - now) / 1000);
            if (rem <= 0) {
                completed.push(t);
            } else {
                survivors.push(t);
                IslandActivityService.publish("timer", t.id, Goodies.timerPayload({
                    id: t.id,
                    label: t.label,
                    totalSeconds: t.totalSeconds,
                    remainingSeconds: rem,
                    completed: false
                }, false, labels));
            }
        }
        if (completed.length > 0) {
            root._timers = survivors;
            for (const done of completed) {
                // Remove the persistent entry first so IslandActivityService registers completion cleanly.
                IslandActivityService.remove("timer", done.id);
                IslandActivityService.publish("timer", done.id, Goodies.timerPayload({
                    id: done.id,
                    label: done.label,
                    totalSeconds: done.totalSeconds,
                    remainingSeconds: 0,
                    completed: true
                }, true, labels));
            }
        }
    }

    onUsbMonitoringWantedChanged: {
        if (root.usbMonitoringWanted)
            root.subscribeUdisks();
        else
            root.unsubscribeUdisks();
    }

    function _rememberUdisksSubscription(response) {
        const id = response?.result?.subscriptionId;
        if (response?.error || !id)
            return;
        if (!root._udisksSubscribed) {
            if (DMSService.isConnected)
                DMSService.dbusUnsubscribe(id, null);
            return;
        }
        root._udisksSubscriptionIds = root._udisksSubscriptionIds.concat([id]);
    }

    function subscribeUdisks() {
        if (!root.usbMonitoringWanted || root._udisksSubscribed)
            return;
        root._udisksSubscribed = true;
        root._knownMounts = null;
        DMSService.dbusSubscribe("system", root.udisksService, "", root.objectManagerIface, "InterfacesAdded", root._rememberUdisksSubscription);
        DMSService.dbusSubscribe("system", root.udisksService, "", root.objectManagerIface, "InterfacesRemoved", root._rememberUdisksSubscription);
        DMSService.dbusSubscribe("system", root.udisksService, "", root.propertiesIface, "PropertiesChanged", root._rememberUdisksSubscription);
        root.usbRefreshAction.schedule();
    }

    function unsubscribeUdisks() {
        if (!root._udisksSubscribed)
            return;
        root._udisksSubscribed = false;
        root._knownMounts = null;
        const ids = root._udisksSubscriptionIds;
        root._udisksSubscriptionIds = [];
        if (DMSService.isConnected)
            ids.forEach(id => DMSService.dbusUnsubscribe(id, null));
        IslandActivityService.clearSource("drive");
    }

    function publishDriveMount(addedMount, announce) {
        IslandActivityService.publish("drive", addedMount.activityId, {
            category: "hardware",
            position: "right",
            persistent: root.usbPersistent,
            dismissible: true,
            announce: announce === true,
            compact: "label",
            stableCompact: "icon",
            icon: "usb",
            title: addedMount.label,
            subtitle: I18n.tr("Connected", "island removable drive connected subtitle"),
            status: addedMount.mountPoint,
            actions: [
                {
                    id: "open",
                    label: I18n.tr("Open", "island removable drive open in file manager action"),
                    role: "primary"
                },
                {
                    id: "unmount",
                    label: I18n.tr("Disconnect", "island removable drive unmount action")
                }
            ]
        });
    }

    function refreshRemovableMounts() {
        if (!root._udisksSubscribed || !root.usbMonitoringWanted)
            return;
        DMSService.dbusCall("system", root.udisksService, root.udisksPath, root.objectManagerIface, "GetManagedObjects", [], response => {
            if (!root._udisksSubscribed || response?.error || !response?.result)
                return;
            const rawObjects = response.result?.values ? response.result.values[0] : response.result;
            const mounts = Goodies.extractRemovableMounts(rawObjects);
            const prevMounts = root._knownMounts || {};
            const diff = Goodies.diffRemovableMounts(root._knownMounts, mounts);
            root._knownMounts = diff.nextMap;
            for (const removedPath of diff.removed) {
                const removedId = prevMounts[removedPath]?.activityId || Goodies.driveActivityId(removedPath);
                IslandActivityService.remove("drive", removedId);
            }
            for (const addedMount of diff.added)
                root.publishDriveMount(addedMount, true);
        });
    }

    function _findMountForActivityId(id) {
        if (!root._knownMounts || !id)
            return null;
        if (root._knownMounts[id])
            return root._knownMounts[id];
        const paths = Object.keys(root._knownMounts);
        for (let i = 0; i < paths.length; i++) {
            const mount = root._knownMounts[paths[i]];
            if (mount && mount.activityId === id)
                return mount;
        }
        return null;
    }

    function canClaimScreenshot(screenName = "") {
        if (root.refCount <= 0)
            return false;
        const keys = Object.keys(root._hostFeatures);
        for (let i = 0; i < keys.length; i++) {
            const key = keys[i];
            if (root._hostFeatures[key]?.screenshots !== true)
                continue;
            let hostScreen = "";
            let hostBarId = "";
            try {
                const parsed = JSON.parse(key);
                if (!Array.isArray(parsed))
                    continue;
                hostScreen = String(parsed[0] ?? "");
                hostBarId = String(parsed[1] ?? "");
            } catch (_e) {
                continue;
            }
            if (screenName && hostScreen !== screenName)
                continue;
            if (IslandActivityService.canPresentSource("screenshot", hostScreen, hostBarId))
                return true;
        }
        return false;
    }

    property var _pendingClipCleanups: []

    property Timer clipCleanupTimer: Timer {
        interval: 600
        repeat: false
        onTriggered: root._flushPendingClipCleanups()
    }

    function _queueClipCleanup(previewPath, keepPreviewPath = "") {
        const path = String(previewPath || "");
        if (!path || path === keepPreviewPath)
            return;
        if (root._pendingClipCleanups.indexOf(path) < 0)
            root._pendingClipCleanups = root._pendingClipCleanups.concat([path]);
        clipCleanupTimer.restart();
    }

    function _flushPendingClipCleanups() {
        const paths = root._pendingClipCleanups;
        if (paths.length === 0)
            return;
        root._pendingClipCleanups = [];
        for (let i = 0; i < paths.length; i++)
            root._cleanupClipPreview(paths[i]);
    }

    function _cleanupClipPreview(previewPath, keepPreviewPath = "") {
        const path = String(previewPath || "");
        if (!path || path === keepPreviewPath)
            return;
        if (path.indexOf("/dms-ss-clip-") < 0 || path.indexOf("/../") >= 0 || path.endsWith("/.."))
            return;
        const runtimeDir = Quickshell.env("XDG_RUNTIME_DIR") || "";
        const inRuntime = (runtimeDir && path.startsWith(runtimeDir + "/")) || path.startsWith("/run/user/");
        if (!inRuntime)
            return;
        Quickshell.execDetached(["rm", "-f", "--", path]);
    }

    function _pruneScreenshots() {
        const currentIds = Object.keys(root._screenshots);
        if (currentIds.length === 0)
            return;
        const active = {};
        for (const entry of IslandActivityService.entries) {
            if (entry?.source === "screenshot" && entry.id)
                active[entry.id] = true;
        }
        let changed = false;
        const next = {};
        for (let i = 0; i < currentIds.length; i++) {
            const id = currentIds[i];
            const meta = root._screenshots[id];
            if (active[id] || id === root._publishingScreenshotId) {
                next[id] = meta;
                continue;
            }
            changed = true;
            root._queueClipCleanup(meta?.previewPath, root._incomingScreenshotPreview);
        }
        if (changed)
            root._screenshots = next;
    }

    function screenshotInfo(id) {
        return id ? (root._screenshots[id] ?? null) : null;
    }

    function handleCapturedIpc(rawPayload) {
        let parsed;
        try {
            parsed = JSON.parse(String(rawPayload || ""));
        } catch (_e) {
            return false;
        }
        return root.presentScreenshot(parsed);
    }

    function presentScreenshot(capture) {
        if (!capture || typeof capture !== "object")
            return false;
        const focusedScreen = CompositorService.getFocusedScreen()?.name ?? "";
        if (!root.canClaimScreenshot(focusedScreen) && !root.canClaimScreenshot(""))
            return false;
        const filePath = String(capture.filePath || "").trim();
        const previewPath = String(capture.previewPath || "").trim();
        if (!filePath && !previewPath && capture.clipboard !== true)
            return false;

        const built = Goodies.screenshotPayload(capture, {
            capturedTitle: I18n.tr("Screenshot", "noun, settings page name for screenshot defaults"),
            clipboardOnlyTitle: I18n.tr("Screenshot copied"),
            copiedText: I18n.tr("Copied to clipboard"),
            savedText: I18n.tr("Saved"),
            annotateText: I18n.tr("Annotate"),
            shelfText: I18n.tr("Hold on Shelf"),
            openText: I18n.tr("Open")
        });
        const id = "latest";
        const prevScreenshots = root._screenshots;
        const oldPreview = prevScreenshots[id]?.previewPath ?? "";
        const next = Object.assign({}, prevScreenshots);
        next[id] = built.meta;
        root._screenshots = next;
        root._incomingScreenshotPreview = previewPath;
        root._publishingScreenshotId = id;
        let published = false;
        try {
            published = IslandActivityService.publish("screenshot", id, built.payload);
        } finally {
            root._publishingScreenshotId = "";
            root._incomingScreenshotPreview = "";
        }
        if (!published) {
            root._screenshots = prevScreenshots;
            return false;
        }
        if (oldPreview && oldPreview !== previewPath)
            root._queueClipCleanup(oldPreview, previewPath);
        return true;
    }

    function suppressNiriScreenshot(rawPath) {
        if (!rawPath)
            return;
        const path = Paths.strip(String(rawPath).trim());
        if (!path || !path.startsWith("/"))
            return;
        const now = Date.now();
        const next = {};
        for (const key of Object.keys(root._suppressedNiriPaths)) {
            if (now - root._suppressedNiriPaths[key] <= 8000)
                next[key] = root._suppressedNiriPaths[key];
        }
        next[path] = now;
        root._suppressedNiriPaths = next;
    }

    function claimNiriScreenshot(rawPath) {
        if (!rawPath)
            return false;
        const path = Paths.strip(String(rawPath).trim());
        if (!path || !path.startsWith("/") || Goodies.isNiriInternalWindowCapturePath(path))
            return false;
        const now = Date.now();
        if (root._suppressedNiriPaths[path] && now - root._suppressedNiriPaths[path] <= 8000)
            return false;
        const focusedScreen = CompositorService.getFocusedScreen()?.name ?? "";
        if (!root.canClaimScreenshot(focusedScreen) && !root.canClaimScreenshot(""))
            return false;
        const pruned = {};
        for (const key of Object.keys(root._recentNiriClaims)) {
            const ts = root._recentNiriClaims[key];
            if (now - ts <= 8000)
                pruned[key] = ts;
        }
        root._recentNiriClaims = pruned;
        if (pruned[path] && now - pruned[path] <= 4000)
            return true;
        const claimed = root.presentScreenshot({
            filePath: path,
            clipboard: true,
            format: "png"
        });
        if (!claimed)
            return false;
        const nextClaims = Object.assign({}, pruned);
        nextClaims[path] = now;
        root._recentNiriClaims = nextClaims;
        return true;
    }

    function invokeScreenshotAction(id, action) {
        const meta = root.screenshotInfo(id);
        if (action === "dismiss") {
            IslandActivityService.remove("screenshot", id);
            return;
        }
        if (!meta)
            return;
        if (action === "open") {
            if (meta.fileUri)
                Qt.openUrlExternally(meta.fileUri);
            IslandActivityService.remove("screenshot", id);
            return;
        }
        if (action === "shelf") {
            if (meta.filePath)
                root.addShelfFile(meta.filePath);
            IslandActivityService.remove("screenshot", id);
            return;
        }
        if (action === "annotate") {
            if (!meta.filePath || typeof root.markupOpener !== "function")
                return;
            const slash = meta.filePath.lastIndexOf("/");
            const dir = slash > 0 ? meta.filePath.slice(0, slash) : "/";
            const filename = slash >= 0 ? meta.filePath.slice(slash + 1) : meta.filePath;
            const res = root.markupOpener({
                cursor: false,
                image: meta.filePath,
                preserveImage: true,
                finish: [
                    "--format=" + meta.format,
                    "--dir=" + dir,
                    "--filename=" + filename,
                    "--no-file=false",
                    "--no-clipboard=" + (!meta.clipboard),
                    "--no-notify=false"
                ]
            });
            if (res !== "DRAW_OPENED") {
                ToastService.showError(I18n.tr("Screenshot", "noun, settings page name for screenshot defaults"), String(res || "DRAW_FAILED"));
                return;
            }
            IslandActivityService.remove("screenshot", id);
            return;
        }
        if (action === "delete") {
            if (!meta.filePath || !meta.filePath.startsWith("/"))
                return;
            const targetUri = meta.fileUri || Goodies.fileUrlForPath(meta.filePath);
            IslandActivityService.remove("screenshot", id);
            Proc.runCommand("ss-delete-" + id, ["rm", "-f", "--", meta.filePath], (output, exitCode) => {
                if (exitCode !== 0) {
                    ToastService.showError(I18n.tr("Delete", "verb, delete button and confirm action"), String(output || "").trim() || meta.filePath);
                    return;
                }
                if (targetUri && root.shelfItems.some(item => item.uri === targetUri))
                    root.shelfItems = root.shelfItems.filter(item => item.uri !== targetUri);
            });
        }
    }

    function handleActivityAction(source, id, action) {
        if (source === "screenshot") {
            root.invokeScreenshotAction(id, action);
            return;
        }
        if (source === "privacy" && id === "sensors" && action === "toggle-mute") {
            if (!AudioService.source?.audio)
                return;
            SessionData.suppressOSDTemporarily();
            AudioService.toggleMicMute();
            return;
        }
        if (source === "recording" && id === "screencast" && action === "stop") {
            root._recordingDismissed = true;
            IslandActivityService.remove("recording", "screencast");
            return;
        }
        if (source === "timer") {
            if (action === "add60")
                root.addTimerSeconds(60, id);
            else if (action === "add300")
                root.addTimerSeconds(300, id);
            else if (action === "cancel")
                root.cancelTimer(id);
            else if (action === "dismiss")
                IslandActivityService.remove("timer", id);
            return;
        }
        if (source === "vpn" && id === "active" && action === "disconnect") {
            if (root.nmVpnActive)
                DMSNetworkService.toggleVpn();
            else if (root.tailscaleVpnActive)
                TailscaleService.disconnectTailscale(null);
            return;
        }
        if (source === "drive") {
            const mount = root._findMountForActivityId(id);
            if (action === "open") {
                const url = mount?.mountPoint ? Goodies.fileUrlForPath(mount.mountPoint) : "";
                if (url)
                    Qt.openUrlExternally(url);
            } else if (action === "unmount") {
                if (!mount || String(mount.path || "").indexOf("/org/freedesktop/UDisks2/") !== 0)
                    return;
                DMSService.dbusCall("system", root.udisksService, mount.path, root.filesystemIface, "Unmount", [{}], response => {
                    if (response?.error)
                        root.log.warn("Unmount failed for", mount.path, response.error);
                    else
                        IslandActivityService.remove("drive", mount.activityId);
                });
            }
        }
    }

    property Ref privacyRef: Ref {
        service: PrivacyService
        active: root.recordingWanted || root.privacyWanted
    }

    property Ref tailscaleRef: Ref {
        service: TailscaleService
        active: root.vpnWanted && DMSService.capabilities.includes("tailscale")
    }

    property Timer recordingTimer: Timer {
        interval: 1000
        repeat: true
        running: root.recordingWingActive
        onTriggered: root.publishRecording(false)
    }

    property Timer countdownTimer: Timer {
        interval: 1000
        repeat: true
        running: root._timers.length > 0 && (root.refCount > 0 || IslandActivityService.islandAvailable)
        onTriggered: root.tickTimers()
    }

    property DeferredAction usbRefreshAction: DeferredAction {
        onTriggered: root.refreshRemovableMounts()
    }

    property Connections dmsConnection: Connections {
        target: DMSService
        enabled: root._udisksSubscribed
        function onDbusSignalReceived(subscriptionId, data) {
            const matchedSub = root._udisksSubscriptionIds.indexOf(subscriptionId) >= 0;
            const matchedPath = data?.path?.indexOf("/org/freedesktop/UDisks2/") === 0;
            if (!matchedSub && !matchedPath)
                return;
            if (data?.member === "PropertiesChanged" && data.body?.[0] !== root.filesystemIface && data.body?.[0] !== root.blockIface)
                return;
            root.usbRefreshAction.schedule();
        }
    }

    property Connections actionConnection: Connections {
        target: IslandActivityService
        function onActionInvoked(source, id, action) {
            root.handleActivityAction(source, id, action);
        }
        function onEntriesChanged() {
            root._pruneScreenshots();
        }
    }

    Component.onCompleted: {
        root.syncPrivacyPod();
        root.syncVpnPod();
    }
    Component.onDestruction: root._flushPendingClipCleanups()

    property IpcHandler timerIpc: IpcHandler {
        target: "islandTimer"

        function start(seconds: string): string {
            return root.startTimer(seconds, "");
        }

        function startNamed(seconds: string, label: string): string {
            return root.startTimer(seconds, label);
        }

        function add(seconds: string, id: string): string {
            return root.addTimerSeconds(seconds, id);
        }

        function cancel(id: string): string {
            return root.cancelTimer(id);
        }

        function clear(): string {
            return root.clearTimers();
        }

        function status(): string {
            const now = Date.now();
            return JSON.stringify(root._timers.map(t => ({
                id: t.id,
                label: t.label,
                totalSeconds: t.totalSeconds,
                remainingSeconds: Math.max(0, Math.ceil((t.endsAtMs - now) / 1000))
            })));
        }
    }

    property IpcHandler shelfIpc: IpcHandler {
        target: "islandShelf"

        function addFile(path: string): string {
            return root.addShelfFile(path);
        }

        function addText(text: string): string {
            const added = root.addShelfDrop([], text);
            return added > 0 ? "SHELF_ADDED:" + (root.shelfItems[0]?.id ?? "") : "SHELF_SKIPPED";
        }

        function remove(id: string): string {
            return root.removeShelfItem(id);
        }

        function clear(): string {
            return root.clearShelf();
        }

        function status(): string {
            return JSON.stringify(root.shelfItems);
        }
    }
}
