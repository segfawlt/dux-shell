pragma ComponentBehavior: Bound

import qs.Modules.SurfaceWidgets
import QtQuick
import Quickshell
import qs.Common
import qs.Modules.DDash
import qs.Modules.DIsland.Activities
import qs.Services
import qs.Widgets
import "../../Common/IslandActivities.js" as Activities
import "../../Common/IslandGoodies.js" as Goodies

Item {
    id: root

    required property IslandController controller
    required property var mediaModel
    required property var systemModel
    required property var notificationModel
    required property var launcherController
    property var barBody: null
    property var launcherTransientSurfaceTracker: null
    property var effectiveScreen: null
    property bool reducedMotion: false
    property real springStiffness: 600
    property real springDamping: 49
    property real springMass: 1
    property real hostOriginX: 0
    property real hostOriginY: 0
    property string palette: "default"
    property bool highContrast: false
    property bool borderEnabled: true
    property real transparency: 1
    property color surfaceBase: Theme.hostSurface
    property string requestedWindow: ""
    property string requestedScreenshotMode: ""
    property bool freeMode: false
    property bool popupClipFade: false
    property bool anchorSnaps: false
    property point anchor
    // Velocity the next applyTarget seeds the spring with; a released drag flings from it.
    property var flingSeed: null
    property real freeMargin: 8
    // Measured from the band centre, not the band start.
    property real anchorAlong: 0
    property real nearInset: 0
    property real bandAlongStart: 0
    property real bandAlongEnd: root.alongExtent
    // Hosted: false while the bar window is still band sized, so the sheet never starts inside a window that clips it.
    property bool hostReady: true
    property bool targetPending: false
    onHostReadyChanged: {
        if (!root.hostReady || !root.targetPending)
            return;
        root.targetPending = false;
        root.applyTarget();
    }
    property Component compactFaceOverride: null
    // "own" paints the palette; "band" wears the host bar's colour with join corners; "none" paints nothing and leaves the silhouette to the frame SDF.
    property string chrome: "own"
    // Flush with the screen edge, with concave flares where it meets it.
    property bool notch: false
    property real notchRadius: Theme.windowRadius
    property color bandColor: Theme.hostSurface
    property bool compactBackground: false
    property color compactBackgroundColor: "transparent"
    readonly property bool embedded: root.chrome !== "own"
    readonly property bool chromeless: root.chrome === "none"

    readonly property color surfaceColor: {
        if (root.highContrast)
            return Theme.highContrastSurface;
        switch (root.palette) {
        case "bright":
            return Theme.surfaceBright;
        case "dim":
            return Theme.surfaceDim;
        }
        return root.surfaceBase;
    }
    readonly property bool popupStyled: root.controller.expanded
    readonly property real islandOpacity: Math.max(0, Math.min(1, root.transparency))
    readonly property bool activityColors: SettingsData.islandSetting(root.controller.barConfig, "islandActivityColors")
    readonly property var liveActivity: root.controller.liveActive ? root.controller.liveEntry : null
    readonly property string activityRole: {
        if (!root.activityColors)
            return "";
        const override = root.controller.expanded ? (root.liveActivity?.expandedBackground || root.liveActivity?.background) : root.liveActivity?.background;
        if (override)
            return override;
        if (root.controller.notificationActive && root.notificationModel.critical)
            return "error";
        return Activities.severityRole(root.liveActivity?.severity);
    }
    readonly property string configuredRole: Activities.surfaceRole(SettingsData.islandSetting(root.controller.barConfig, root.controller.expanded ? "islandExpandedColor" : "islandCompactColor"))
    // Black only while compact: expanded pages are built on the theme surface.
    readonly property string notchRole: root.controller.notchWraps && !root.controller.expanded && SettingsData.islandSetting(root.controller.barConfig, "islandNotchBlend") ? "notch" : ""
    readonly property string surfaceRole: root.highContrast ? "" : (root.activityRole || root.configuredRole || root.notchRole)
    readonly property bool ownColor: root.surfaceRole !== ""
    readonly property bool mediaAccentWanted: root.controller.mediaAccent && !root.highContrast && !root.controller.expanded && root.controller.mediaAvailable && (root.controller.activeActivity === "media" || root.controller.activeActivity === "mediaplayback")
    // Loaded lazily so MediaAccentService and TrackArtService stay uninstantiated when disabled.
    Loader {
        id: mediaAccentLoader
        active: root.mediaAccentWanted
        sourceComponent: QtObject {
            readonly property bool active: MediaAccentService.artAccent
            readonly property color fill: MediaAccentService.accentSecondaryContainer
            readonly property color foreground: MediaAccentService.onAccentSecondaryContainer
        }
    }
    readonly property bool mediaAccentActive: root.mediaAccentWanted && (mediaAccentLoader.item?.active ?? false)
    readonly property bool ownColorVisible: root.ownColor && (!root.chromeless || (root.compactBackground && root.morphProgress < 0.5))
    readonly property color surfaceForeground: root.ownColorVisible ? root.controller.roleForeground(root.surfaceRole) : root.mediaAccentActive ? mediaAccentLoader.item.foreground : Theme.surfaceText
    readonly property color activityForeground: !root.highContrast && root.activityColors && root.liveActivity?.foreground ? root.controller.roleForeground(root.liveActivity.foreground) : root.surfaceForeground
    readonly property color effectiveSurfaceColor: {
        if (root.ownColor)
            return Theme.withAlpha(root.controller.roleFill(root.surfaceRole), root.islandOpacity);
        if (root.mediaAccentActive)
            return Theme.withAlpha(mediaAccentLoader.item.fill, root.islandOpacity);
        return root.embedded ? root.bandColor : root.highContrast ? Theme.highContrastSurface : Theme.withAlpha(root.surfaceColor, root.islandOpacity);
    }
    property color animatedSurfaceColor: root.effectiveSurfaceColor
    Behavior on animatedSurfaceColor {
        enabled: !root.reducedMotion
        ColorAnimation {
            duration: Theme.expressiveDurations.expressiveFastEffects
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Theme.expressiveCurves.expressiveFastEffects
        }
    }
    readonly property real surfaceOpacity: root.effectiveSurfaceColor.a
    readonly property bool shadowEnabled: !root.chromeless && root.surfaceOpacity > 0 && Theme.elevationEnabled && SettingsData.barElevationEnabled
    readonly property string autoBarShadowDirection: root.controller.edge
    readonly property string effectiveShadowDirection: Theme.elevationLightDirection === "autoBar" ? autoBarShadowDirection : Theme.elevationLightDirection
    readonly property real currentSurfaceRadius: Math.max(0, motion.currentTopLeftRadius, motion.currentBottomLeftRadius)
    readonly property color notificationAccentColor: {
        if (!root.controller.notificationActive)
            return "transparent";
        if (root.notificationModel.critical)
            return Theme.error;
        if (root.notificationModel.important)
            return Theme.warning;
        return "transparent";
    }
    readonly property real effectiveBorderWidth: {
        if (root.embedded || root.chromeless)
            return 0;
        if (root.notificationAccentColor !== "transparent")
            return 1.5;
        if (root.highContrast)
            return 2;
        if (!root.borderEnabled)
            return 0;
        return Math.max(Theme.layerOutlineWidth, BlurService.standaloneBorderWidth);
    }
    readonly property color effectiveBorderColor: {
        if (root.embedded || root.chromeless)
            return "transparent";
        if (root.notificationAccentColor !== "transparent")
            return root.notificationAccentColor;
        if (root.highContrast)
            return Theme.outlineStrong;
        if (!root.borderEnabled)
            return "transparent";
        if (!root.controller.expanded) {
            if (root.surfaceRole === "error")
                return Theme.withAlpha(Theme.error, 0.65);
            if (root.surfaceRole === "warning")
                return Theme.withAlpha(Theme.warning, 0.65);
            if (root.mediaAccentActive)
                return Theme.withAlpha(mediaAccentLoader.item.foreground, 0.3);
            if (root.controller.pointerInside)
                return Theme.outlineButton;
        }
        return BlurService.standaloneBorderColor;
    }

    readonly property bool detachedPodsActive: root.controller.detachedPodsEnabled && !root.controller.dotMode
    readonly property string detachedEntriesVersion: root.detachedPodsActive ? JSON.stringify(root.controller.stableActivities.map(e => [e.source, e.id, e.revision, e.position])) : ""
    property var detachedPodOrder: ({
            lead: [],
            trail: []
        })
    property var detachedPodSnapshots: ({})
    property var detachedPodSizes: ({})
    property var _podHoverSet: ({})
    readonly property bool anyPodHovered: Object.keys(root._podHoverSet).length > 0
    property var frozenPodLayout: null
    readonly property real podCross: root.notch && !root.isVertical ? Math.max(28, root.controller.compactFaceThickness - Theme.spacingXS) : root.controller.compactFaceThickness
    readonly property real podCrossPos: {
        if (!root.isVertical) {
            const offset = root.notch ? Math.max(Theme.spacingXXS, (root.controller.compactFaceThickness - root.podCross) / 2) : root.controller.outerGap;
            return root.farEdge ? root.crossExtent - offset - root.podCross : offset;
        }
        return root.farEdge ? root.crossExtent - root.controller.outerGap - root.podCross : root.controller.outerGap;
    }
    readonly property real detachedMainGap: Math.max(Theme.spacingS, root.notch ? root.joinRadius + Theme.spacingXS : Theme.spacingS)
    readonly property var liveDetachedPodLayout: {
        if (!root.detachedPodsActive)
            return {
                leadPositions: [],
                leadTucked: [],
                trailPositions: [],
                trailTucked: [],
                clusterStart: root.targetAlongPos,
                clusterEnd: root.targetAlongPos + root.targetVisualAlong
            };
        const leadSizes = root.detachedPodOrder.lead.map(key => root.detachedPodSizes[key] ?? root.podCross);
        const trailSizes = root.detachedPodOrder.trail.map(key => root.detachedPodSizes[key] ?? root.podCross);
        return Goodies.layoutDetachedPods(root.targetAlongPos, root.targetVisualAlong, leadSizes, trailSizes, root.detachedMainGap, Theme.spacingXS, Theme.spacingS, Math.max(Theme.spacingS, root.alongExtent - Theme.spacingS));
    }
    readonly property var detachedPodLayout: root.controller.expanded && root.frozenPodLayout ? root.frozenPodLayout : root.liveDetachedPodLayout
    readonly property real podLeadTrackOffset: root.controller.expanded ? 0 : Goodies.detachedPodOffset(false, root.currentAlongPos, root.currentVisualAlong, root.targetAlongPos, root.targetVisualAlong)
    readonly property real podTrailTrackOffset: root.controller.expanded ? 0 : Goodies.detachedPodOffset(true, root.currentAlongPos, root.currentVisualAlong, root.targetAlongPos, root.targetVisualAlong)
    readonly property bool hasVisibleDetachedPods: root.detachedPodsActive && !root.controller.expanded && (root.detachedPodOrder.lead.length > 0 || root.detachedPodOrder.trail.length > 0)
    readonly property real clusterTargetStart: root.hasVisibleDetachedPods ? Math.min(root.targetAlongPos, root.liveDetachedPodLayout.clusterStart) : root.targetAlongPos
    readonly property real clusterTargetEnd: root.hasVisibleDetachedPods ? Math.max(root.targetAlongPos + root.targetVisualAlong, root.liveDetachedPodLayout.clusterEnd) : root.targetAlongPos + root.targetVisualAlong
    readonly property real clusterTargetSpan: Math.max(0, root.clusterTargetEnd - root.clusterTargetStart)
    readonly property real clusterVisualStart: root.hasVisibleDetachedPods ? Math.min(root.currentAlongPos, root.liveDetachedPodLayout.leadPositions.length > 0 ? root.liveDetachedPodLayout.clusterStart + root.podLeadTrackOffset : root.currentAlongPos) : root.currentAlongPos
    readonly property real clusterVisualEnd: root.hasVisibleDetachedPods ? Math.max(root.currentAlongPos + root.currentVisualAlong, root.liveDetachedPodLayout.trailPositions.length > 0 ? root.liveDetachedPodLayout.clusterEnd + root.podTrailTrackOffset : root.currentAlongPos + root.currentVisualAlong) : root.currentAlongPos + root.currentVisualAlong
    readonly property real clusterVisualSpan: Math.max(0, root.clusterVisualEnd - root.clusterVisualStart)

    function detachedPodIndexOf(key) {
        for (let i = 0; i < detachedPodModel.count; i++) {
            if (detachedPodModel.get(i).entryKey === key)
                return i;
        }
        return -1;
    }

    function setPodHovered(key, hovered) {
        const exists = key in root._podHoverSet;
        if (hovered === exists)
            return;
        const next = Object.assign({}, root._podHoverSet);
        if (hovered)
            next[key] = true;
        else
            delete next[key];
        root._podHoverSet = next;
        root.updateFittsPointerInside();
    }

    function syncDetachedPods() {
        const entries = root.detachedPodsActive ? root.controller.stableActivities : [];
        const lead = [];
        const trail = [];
        const nextSnaps = Object.assign({}, root.detachedPodSnapshots);
        let snapsChanged = false;
        const keys = [];
        for (let i = 0; i < entries.length; i++) {
            const entry = entries[i];
            const key = Activities.identity(entry);
            if (!nextSnaps[key] || nextSnaps[key].revision !== entry.revision) {
                nextSnaps[key] = entry;
                snapsChanged = true;
            }
            if (entry.position === "right")
                trail.push(key);
            else
                lead.push(key);
            keys.push(key);
        }
        if (snapsChanged)
            root.detachedPodSnapshots = nextSnaps;
        // Update order before mutating detachedPodModel so new delegates resolve their slot index on creation.
        root.detachedPodOrder = {
            lead: lead,
            trail: trail
        };
        for (let j = 0; j < keys.length; j++) {
            const key = keys[j];
            if (root.detachedPodIndexOf(key) < 0)
                detachedPodModel.append({
                    entryKey: key
                });
        }
    }

    function updateDetachedPodSize(key, size) {
        const next = Math.ceil(Math.max(root.podCross, Number(size) || 0));
        if (root.detachedPodSizes[key] === next)
            return;
        const copy = Object.assign({}, root.detachedPodSizes);
        copy[key] = next;
        root.detachedPodSizes = copy;
    }

    function removeRetiredDetachedPod(key) {
        if (root.detachedPodsActive && root.controller.stableActivities.some(entry => Activities.identity(entry) === key))
            return;
        const idx = root.detachedPodIndexOf(key);
        if (idx >= 0)
            detachedPodModel.remove(idx);
        if (key in root.detachedPodSnapshots) {
            const snaps = Object.assign({}, root.detachedPodSnapshots);
            delete snaps[key];
            root.detachedPodSnapshots = snaps;
        }
        if (key in root.detachedPodSizes) {
            const copy = Object.assign({}, root.detachedPodSizes);
            delete copy[key];
            root.detachedPodSizes = copy;
        }
        root.setPodHovered(key, false);
    }

    onDetachedEntriesVersionChanged: root.syncDetachedPods()
    onDetachedPodsActiveChanged: root.syncDetachedPods()

    signal scrollWheel(var wheel)

    readonly property alias inputMaskItem: inputEnvelope
    readonly property alias fittsStripItem: fittsStrip
    readonly property alias surfaceMotion: motion
    readonly property bool motionRunning: motion.running
    onMotionRunningChanged: {
        if (!motionRunning && requestedWindow)
            openWindow.restart();
        if (motionRunning) {
            motionStartBounds = Qt.rect(currentVisualX, currentVisualY, currentVisualWidth, currentVisualHeight);
            return;
        }
        if (!controller.expanded)
            root.frozenPodLayout = null;
        controller.releaseIdleVisuals();
    }
    readonly property real springTimeConstantMs: motion.timeConstantMs
    property real trackedCrossExtent: 0
    property real fadeCompactCross: 48
    property real fadeExpandedCross: 352
    property bool wasExpanded: false
    property bool holdMorphExpanded: false
    property rect motionStartBounds: Qt.rect(0, 0, 0, 0)
    readonly property bool isVertical: root.controller.isVertical
    readonly property bool farEdge: root.controller.edge === "bottom" || root.controller.edge === "right"
    readonly property real alongExtent: root.isVertical ? root.height : root.width
    readonly property real crossExtent: root.isVertical ? root.width : root.height
    readonly property bool snapsAlongEdges: root.notch || (root.embedded && !root.chromeless)
    readonly property real dpr: CompositorService.getScreenScale(root.effectiveScreen)
    readonly property real motionAlong: isVertical ? motion.currentHeight : motion.currentWidth
    readonly property real motionAlongPos: (alongExtent - motionAlong) / 2 + motion.currentOffsetAlong
    readonly property real currentAlongPos: snapsAlongEdges ? Theme.snap(motionAlongPos, dpr) : motionAlongPos
    readonly property real currentVisualAlong: snapsAlongEdges ? Theme.snap(motionAlongPos + motionAlong, dpr) - currentAlongPos : motionAlong
    readonly property real currentVisualWidth: isVertical ? motion.currentWidth : currentVisualAlong
    readonly property real currentVisualHeight: isVertical ? currentVisualAlong : motion.currentHeight
    readonly property real currentVisualCross: isVertical ? motion.currentWidth : motion.currentHeight
    readonly property real currentCrossPos: farEdge ? crossExtent - motion.currentOffsetCross - currentVisualCross : motion.currentOffsetCross
    readonly property real currentVisualX: isVertical ? currentCrossPos : currentAlongPos
    readonly property real currentVisualY: isVertical ? currentAlongPos : currentCrossPos
    readonly property real targetAlongPos: Math.round((alongExtent - (isVertical ? motion.targetHeight : motion.targetWidth)) / 2 + motion.targetOffsetAlong)
    readonly property real targetCrossPos: farEdge ? crossExtent - Math.round(motion.targetOffsetCross) - (isVertical ? motion.targetWidth : motion.targetHeight) : Math.round(motion.targetOffsetCross)
    readonly property real targetVisualX: isVertical ? targetCrossPos : targetAlongPos
    readonly property real targetVisualY: isVertical ? targetAlongPos : targetCrossPos
    readonly property real targetScreenX: targetVisualX + root.hostOriginX
    readonly property real targetScreenY: targetVisualY + root.hostOriginY
    readonly property real targetVisualWidth: motion.targetWidth
    readonly property real currentScreenX: currentVisualX + root.hostOriginX
    readonly property real currentScreenY: currentVisualY + root.hostOriginY
    readonly property real targetVisualHeight: motion.targetHeight
    readonly property real targetVisualAlong: isVertical ? motion.targetHeight : motion.targetWidth
    readonly property real morphProgress: {
        if (root.holdMorphExpanded)
            return 1;
        const span = fadeExpandedCross - fadeCompactCross;
        if (Math.abs(span) < 1)
            return controller.expanded ? 1 : 0;
        return Math.max(0, Math.min(1, (currentVisualCross - fadeCompactCross) / span));
    }

    // Where expanded content starts on screen: past the camera notch when the island wraps it.
    readonly property QtObject resizeGeometry: QtObject {
        readonly property real renderedX: root.currentScreenX
        readonly property real renderedY: root.currentScreenY + (root.controller.expandedTarget?.faceInset ?? 0)

        function controlCenterXFor(width) {
            const target = root.resolveTarget(root.controller.controlCenterTargetFor(width));
            if (!root.isVertical)
                return Math.round((root.alongExtent - target.width) / 2 + target.offsetAlong) + root.hostOriginX;
            return (root.farEdge ? root.crossExtent - Math.round(target.offsetCross) - target.width : Math.round(target.offsetCross)) + root.hostOriginX;
        }

        function controlCenterYFor(height) {
            const target = root.resolveTarget(root.controller.controlCenterTargetFor(root.controller.controlCenterSheetWidth + root.controller.controlCenterSheetInset, height));
            if (root.isVertical)
                return Math.round((root.alongExtent - target.height) / 2 + target.offsetAlong) + root.hostOriginY;
            return (root.farEdge ? root.crossExtent - Math.round(target.offsetCross) - target.height : Math.round(target.offsetCross)) + root.hostOriginY + (target.faceInset ?? 0);
        }

        function screenXFor(width) {
            if (!root.isVertical)
                return Math.round((root.alongExtent - width) / 2 + (root.embedded ? root.clampAnchored(root.controller.alongOffset + root.anchorAlong, width) : motion.targetOffsetAlong)) + root.hostOriginX;
            const cross = Math.round(motion.targetOffsetCross);
            return (root.farEdge ? root.crossExtent - cross - width : cross) + root.hostOriginX;
        }
    }

    function openAfterCollapse(windowName, screenshotMode = "") {
        requestedScreenshotMode = screenshotMode;
        requestedWindow = windowName;
        controller.requestCollapse();
        openWindow.restart();
    }

    DeferredAction {
        id: openWindow

        onTriggered: {
            if (root.motionRunning || root.controller.expanded)
                return;
            const requested = root.requestedWindow;
            root.requestedWindow = "";
            switch (requested) {
            case "settings":
                PopoutService.focusOrToggleSettings();
                break;
            case "accounts":
                PopoutService.openSettingsWithTab("user_accounts");
                break;
            case "colorPicker":
                PopoutService.showColorPicker();
                break;
            case "notepad":
                PopoutService.openNotepadPopout();
                break;
            case "screenshot":
                if (root.requestedScreenshotMode) {
                    const mode = root.requestedScreenshotMode;
                    root.requestedScreenshotMode = "";
                    Quickshell.execDetached([Proc.dmsBin, "screenshot", mode]);
                }
                break;
            }
        }
    }

    function descriptorCross(target) {
        return root.isVertical ? target.width : target.height;
    }

    function descriptorAlong(target) {
        return root.isVertical ? target.height : target.width;
    }

    // Free mode re-centres the target on the anchor and clamps it on screen, so the centre glides
    // between the compact and expanded positions instead of pinning the top-left corner.
    function clampFree(value, size, extent) {
        const limit = extent - size - root.freeMargin;
        if (limit <= root.freeMargin)
            return Math.round((extent - size) / 2);
        return Math.round(Math.max(root.freeMargin, Math.min(value, limit)));
    }

    // A compact face keeps its slot right up to the band edge; only a sheet that outgrows the slot keeps a margin.
    function clampAnchored(offset, size) {
        const margin = size > root.descriptorAlong(root.controller.compactTarget) ? Theme.spacingS : 0;
        const centre = root.alongExtent / 2;
        const low = root.bandAlongStart + margin + size / 2 - centre;
        const high = root.bandAlongEnd - margin - size / 2 - centre;
        return low > high ? (root.bandAlongStart + root.bandAlongEnd) / 2 - centre : Math.max(low, Math.min(offset, high));
    }

    function resolveTarget(target) {
        if (root.embedded && !root.freeMode) {
            const inset = target.sheet ? root.nearInset : 0;
            const overhang = !target.sheet ? Math.max(0, root.descriptorCross(target) - root.nearInset) : 0;
            const result = Object.assign({}, target, {
                "offsetAlong": root.clampAnchored(target.offsetAlong + root.anchorAlong, root.descriptorAlong(target)),
                "width": target.width + (root.isVertical ? inset : 0),
                "height": target.height + (root.isVertical ? 0 : inset)
            });
            if (overhang > 0.5) {
                const farRadius = root.farEdge ? target.topLeftRadius : (root.isVertical ? target.topRightRadius : target.bottomLeftRadius);
                const radii = root.controller.edgeRadii(0, Math.min(farRadius, overhang));
                result.topLeftRadius = radii[0];
                result.topRightRadius = radii[1];
                result.bottomLeftRadius = radii[2];
                result.bottomRightRadius = radii[3];
            }
            return result;
        }
        if (!root.freeMode) {
            if (target.centerOffsetX === undefined || root.isVertical)
                return target;
            return Object.assign({}, target, {
                "offsetAlong": root.clampAnchored(target.offsetAlong, target.width)
            });
        }
        const x = root.clampFree(root.anchor.x - target.width / 2 + (target.centerOffsetX ?? 0), target.width, root.width);
        const y = root.clampFree(root.anchor.y - target.height / 2, target.height, root.height);
        return Object.assign({}, target, {
            "offsetAlong": root.isVertical ? y + target.height / 2 - root.height / 2 : x + target.width / 2 - root.width / 2,
            "offsetCross": root.isVertical ? x : y
        });
    }

    readonly property real expandedContentInset: root.embedded && !root.freeMode ? root.nearInset : 0

    function applyTarget(seedVelocity) {
        root.targetPending = controller.expanded && !root.hostReady;
        if (root.targetPending)
            return;
        const nextExpanded = controller.expanded;
        if (nextExpanded && !root.wasExpanded) {
            root.frozenPodLayout = root.liveDetachedPodLayout;
            root.holdMorphExpanded = false;
            fadeCompactCross = root.descriptorCross(root.resolveTarget(controller.compactTarget));
            fadeExpandedCross = root.descriptorCross(root.resolveTarget(controller.expandedTarget));
        } else if (nextExpanded && root.wasExpanded) {
            const prevProgress = root.morphProgress;
            const nextCross = Math.max(fadeCompactCross + 1, root.descriptorCross(root.resolveTarget(controller.expandedTarget)));
            if (prevProgress >= 0.95) {
                root.holdMorphExpanded = true;
            } else if (prevProgress > 0 && nextCross > fadeExpandedCross) {
                // Keep morphProgress continuous when target height grows mid-open so faces never fade backward.
                fadeCompactCross = (root.currentVisualCross - prevProgress * nextCross) / (1 - prevProgress);
            }
            fadeExpandedCross = nextCross;
        } else if (!nextExpanded && root.wasExpanded) {
            // Re-seed from the live visual cross before dropping the latch so collapse decays cleanly from 1.0 to 0.0.
            fadeCompactCross = root.descriptorCross(root.resolveTarget(controller.compactTarget));
            fadeExpandedCross = Math.max(fadeCompactCross + 1, root.currentVisualCross);
            root.holdMorphExpanded = false;
        } else {
            root.frozenPodLayout = null;
            root.holdMorphExpanded = false;
            fadeCompactCross = root.descriptorCross(root.resolveTarget(controller.compactTarget));
        }
        root.wasExpanded = nextExpanded;
        if (motion.running)
            root.unionMotionStartBounds();
        const seed = seedVelocity ?? root.flingSeed;
        root.flingSeed = null;
        motion.setTarget(root.resolveTarget(controller.targetDescriptor), seed);
        if (!motion.running) {
            if (!nextExpanded)
                root.frozenPodLayout = null;
            root.controller.releaseIdleVisuals();
        }
    }

    // Neighbours re-layout without animation, so a settled collapsed pill snaps with them; a size change or an open sheet springs.
    function syncAnchor() {
        if (!root.freeMode && !root.embedded)
            return;
        if (root.anchorSnaps) {
            motion.snapTo(root.resolveTarget(controller.targetDescriptor));
            return;
        }
        // targetDescriptor may not have updated yet when the slot resizes, compactTarget has.
        const compact = root.resolveTarget(controller.compactTarget);
        const settledCompact = root.embedded && !motion.running && !controller.expanded && compact.width === motion.targetWidth && compact.height === motion.targetHeight;
        if (settledCompact) {
            motion.snapTo(compact);
            return;
        }
        root.applyTarget();
    }

    onAnchorChanged: root.syncAnchor()
    onAnchorAlongChanged: root.syncAnchor()
    onAlongExtentChanged: root.syncAnchor()
    onBandAlongStartChanged: root.syncAnchor()
    onBandAlongEndChanged: root.syncAnchor()

    function unionMotionStartBounds() {
        const b = root.motionStartBounds;
        const left = Math.min(b.x, root.currentVisualX);
        const top = Math.min(b.y, root.currentVisualY);
        const right = Math.max(b.x + b.width, root.currentVisualX + root.currentVisualWidth);
        const bottom = Math.max(b.y + b.height, root.currentVisualY + root.currentVisualHeight);
        root.motionStartBounds = Qt.rect(left, top, right - left, bottom - top);
    }

    readonly property bool compactMediaGestureActive: !root.controller.expanded && (root.controller.activeActivity === "media" || root.controller.activeActivity === "mediaplayback") && root.controller.mediaAvailable

    // Without a face to swap to, a right-click falls through to the bar's own right-click action.
    function acceptsClick(button) {
        if (button === Qt.RightButton)
            return root.controller.mediaFaceToggleAvailable;
        if (button === Qt.MiddleButton)
            return root.compactMediaGestureActive && (MprisController.activePlayer?.canTogglePlaying ?? false);
        return true;
    }

    function handleClick(button, modifiers) {
        SettingsData.recordBarInteraction(root.effectiveScreen, root.controller.barConfig?.id);
        if (button === Qt.MiddleButton) {
            if (root.compactMediaGestureActive && MprisController.activePlayer?.canTogglePlaying) {
                SessionData.suppressOSDTemporarily();
                MprisController.activePlayer.togglePlaying();
            }
            return;
        }
        if (button === Qt.RightButton)
            root.controller.toggleMediaFace();
        else if (root.controller.hoverExpandBlocked)
            root.controller.blockingPopoutDismissRequested();
        else if ((modifiers & Qt.ShiftModifier) && !root.controller.expanded) {
            if (root.controller.activeActivity === "home")
                root.controller.openHomeDirect();
            else if (root.controller.activeActivity === "media")
                root.controller.requestActivity("media", true, true);
            else if (root.controller.activeActivity === "notification")
                root.controller.requestNotificationCenter(false);
            else if (root.controller.activeActivity === "mediaplayback" && root.controller.mediaAvailable)
                root.controller.requestActivity("media", true, true);
            else if (root.controller.isSystemActivity(root.controller.activeActivity) && root.systemModel.controlCenterSection !== "")
                root.controller.requestControlCenter(root.systemModel.controlCenterSection, false);
            else
                root.controller.requestToggle(true);
        }
        else
            root.controller.requestToggle(true);
    }

    function requestActivityFocus() {
        contentHost.requestActivityFocus();
    }

    Component.onCompleted: {
        trackedCrossExtent = crossExtent;
        wasExpanded = controller.expanded;
        fadeCompactCross = root.descriptorCross(root.resolveTarget(controller.compactTarget));
        fadeExpandedCross = root.descriptorCross(root.resolveTarget(controller.expandedTarget));
        motion.snapTo(root.resolveTarget(controller.targetDescriptor));
    }

    // On a far edge the cross coordinate is measured from the far side, so a host resize
    // shifts everything already in flight by the same delta.
    onCrossExtentChanged: {
        const delta = crossExtent - trackedCrossExtent;
        trackedCrossExtent = crossExtent;
        if (root.freeMode) {
            root.syncAnchor();
            return;
        }
        if (!farEdge || !motion.running || delta === 0)
            return;
        const b = motionStartBounds;
        motionStartBounds = isVertical ? Qt.rect(b.x + delta, b.y, b.width, b.height) : Qt.rect(b.x, b.y + delta, b.width, b.height);
    }

    Connections {
        target: root.controller

        function onTargetDescriptorChanged() {
            root.applyTarget();
        }

        function onExpandedChanged() {
            if (!root.controller.expanded)
                return;
            openWindow.cancel();
            root.requestedWindow = "";
            root.requestedScreenshotMode = "";
        }

        function onWindowActionRequested(windowName, mode) {
            root.openAfterCollapse(windowName, mode);
        }
    }

    VectorSpringMotion {
        id: motion

        reducedMotion: root.reducedMotion || root.controller.panelResizing
        stiffness: root.springStiffness
        damping: root.springDamping
        mass: root.springMass
    }

    // Host and surface are band-sized when embedded; the sheet grows past them after the pill was hovered at rest.
    PointerOverflowMarker {}

    ListModel {
        id: detachedPodModel
    }

    // Frozen start/target union so the Wayland mask is not rewritten every spring frame.
    Item {
        id: inputEnvelope

        readonly property real editPadding: root.controller.editingActivity === "controlcenter" || root.controller.dashDockReserve > 0 ? PopoutMetrics.editOverflow : 0
        readonly property real inputPadding: overshootBudget + editPadding
        readonly property real overshootBudget: {
            if (!motion.running)
                return 0;
            const zeta = motion.damping / (2 * Math.sqrt(Math.max(1, motion.stiffness * motion.mass)));
            if (zeta >= 1)
                return 0;
            const spanX = Math.abs(root.targetVisualX - root.motionStartBounds.x);
            const spanY = Math.abs(root.targetVisualY - root.motionStartBounds.y);
            const spanW = Math.abs(motion.targetWidth - root.motionStartBounds.width);
            const spanH = Math.abs(motion.targetHeight - root.motionStartBounds.height);
            const span = Math.max(spanX, spanY, spanW, spanH);
            return Math.ceil(span * Math.exp(-Math.PI * zeta / Math.sqrt(1 - zeta * zeta)));
        }
        readonly property real baseX: root.isVertical ? root.targetVisualX : root.clusterTargetStart
        readonly property real baseY: root.isVertical ? root.clusterTargetStart : root.targetVisualY
        readonly property real baseW: root.isVertical ? motion.targetWidth : root.clusterTargetSpan
        readonly property real baseH: root.isVertical ? root.clusterTargetSpan : motion.targetHeight
        readonly property real crossMin: root.hasVisibleDetachedPods ? Math.min(root.targetCrossPos, root.podCrossPos) : root.targetCrossPos
        readonly property real crossMax: root.hasVisibleDetachedPods ? Math.max(root.targetCrossPos + (root.isVertical ? motion.targetWidth : motion.targetHeight), root.podCrossPos + root.podCross) : root.targetCrossPos + (root.isVertical ? motion.targetWidth : motion.targetHeight)
        readonly property real envX: root.isVertical ? crossMin : baseX
        readonly property real envY: root.isVertical ? baseY : crossMin
        readonly property real envRight: root.isVertical ? crossMax : baseX + baseW
        readonly property real envBottom: root.isVertical ? baseY + baseH : crossMax

        // Keep the grab inside the Wayland input region while it travels beyond either resize edge.
        x: root.controller.panelResizing ? -root.hostOriginX : (motion.running ? Math.min(root.motionStartBounds.x, envX) : envX) - inputPadding
        y: root.controller.panelResizing ? -root.hostOriginY : (motion.running ? Math.min(root.motionStartBounds.y, envY) : envY) - inputPadding
        width: root.controller.dragPassthrough ? 0 : (root.controller.panelResizing ? (root.effectiveScreen?.width ?? root.width) : (motion.running ? Math.max(root.motionStartBounds.x + root.motionStartBounds.width, envRight) : envRight) + inputPadding - x)
        height: root.controller.dragPassthrough ? 0 : (root.controller.panelResizing ? (root.effectiveScreen?.height ?? root.height) : (motion.running ? Math.max(root.motionStartBounds.y + root.motionStartBounds.height, envBottom) : envBottom) + inputPadding - y)
    }

    Loader {
        anchors.fill: island
        z: island.z - 1
        active: root.shadowEnabled && !root.embedded
        opacity: island.popupClipOpacity
        sourceComponent: shadowComponent
    }

    MorphSurface {
        id: island
        motion: root.surfaceMotion

        x: root.currentVisualX
        y: root.currentVisualY
        width: root.currentVisualWidth
        height: root.currentVisualHeight
        readonly property real popupClipOpacity: {
            if (!root.popupClipFade || !root.controller.popupMode || root.controller.popupShowing)
                return 1;
            const vis = root.isVertical ? (root.farEdge ? root.crossExtent - root.currentVisualX : root.currentVisualX + root.currentVisualWidth) : (root.farEdge ? root.crossExtent - root.currentVisualY : root.currentVisualY + root.currentVisualHeight);
            return Math.max(0, Math.min(1, vis / Math.max(1, Theme.spacingL)));
        }
        opacity: (root.controller.dragPassthrough ? 0.35 : 1) * island.popupClipOpacity
        // Embedded, the band already paints the in-band strip; overhangFill draws the rest, so a translucent band never double-alphas.
        color: root.chromeless || (root.embedded && !root.ownColor) ? "transparent" : root.animatedSurfaceColor
        border.width: root.notch ? 0 : root.effectiveBorderWidth
        border.color: root.notch ? "transparent" : root.effectiveBorderColor

        Behavior on border.color {
            ColorAnimation {
                duration: root.reducedMotion ? 0 : Theme.expressiveDurations.expressiveFastEffects
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Theme.expressiveCurves.expressiveFastEffects
            }
        }

        Rectangle {
            anchors.fill: parent
            anchors.margins: island.border.width
            color: "transparent"
            border.width: !root.notch && root.effectiveBorderWidth > 0 && !Theme.lightSurfaces ? Theme.dividerWidth : 0
            border.color: Theme.withAlpha(Theme.surfaceText, 0.06)
            topLeftRadius: Math.max(0, island.topLeftRadius - island.border.width)
            topRightRadius: Math.max(0, island.topRightRadius - island.border.width)
            bottomLeftRadius: Math.max(0, island.bottomLeftRadius - island.border.width)
            bottomRightRadius: Math.max(0, island.bottomRightRadius - island.border.width)
        }

        Rectangle {
            id: compactPillBg

            anchors.fill: parent
            visible: root.compactBackground && (!root.ownColor || root.chromeless) && opacity > 0
            opacity: 1 - root.morphProgress
            color: root.chromeless && root.ownColor ? Theme.withAlpha(root.controller.roleFill(root.surfaceRole), root.islandOpacity) : root.compactBackgroundColor
            border.width: root.borderEnabled ? Theme.dividerWidth : 0
            border.color: root.notificationAccentColor !== "transparent" ? root.notificationAccentColor : (root.surfaceRole === "error" ? Theme.withAlpha(Theme.error, 0.55) : root.surfaceRole === "warning" ? Theme.withAlpha(Theme.warning, 0.5) : root.controller.pointerInside ? Theme.outlineButton : Theme.outlineVariant)
            topLeftRadius: parent.topLeftRadius
            topRightRadius: parent.topRightRadius
            bottomLeftRadius: parent.bottomLeftRadius
            bottomRightRadius: parent.bottomRightRadius

            Rectangle {
                anchors.fill: parent
                anchors.margins: compactPillBg.border.width
                visible: compactPillBg.border.width > 0 && !Theme.lightSurfaces
                color: "transparent"
                border.width: Theme.dividerWidth
                border.color: Theme.withAlpha(Theme.surfaceText, 0.06)
                topLeftRadius: Math.max(0, compactPillBg.topLeftRadius - compactPillBg.border.width)
                topRightRadius: Math.max(0, compactPillBg.topRightRadius - compactPillBg.border.width)
                bottomLeftRadius: Math.max(0, compactPillBg.bottomLeftRadius - compactPillBg.border.width)
                bottomRightRadius: Math.max(0, compactPillBg.bottomRightRadius - compactPillBg.border.width)
            }
        }

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            onPressed: mouse => mouse.accepted = root.acceptsClick(mouse.button)
            enabled: !root.controller.expanded || !root.controller.activityOwnsBlankClicks
            onClicked: mouse => root.handleClick(mouse.button, mouse.modifiers)
            onWheel: wheel => {
                if (root.controller.expanded) {
                    wheel.accepted = false;
                    return;
                }
                if (root.compactMediaGestureActive && root.controller.handleMediaWheel(wheel))
                    return;
                root.scrollWheel(wheel);
                wheel.accepted = true;
            }
        }

        DropArea {
            anchors.fill: parent
            enabled: !root.controller.inputSuspended && !root.controller.dragPassthrough && !(root.controller.expanded && root.controller.activeActivity === "clipboard")

            onEntered: drag => {
                if (!drag.hasUrls && !drag.hasText) {
                    drag.accepted = false;
                    return;
                }
                root.controller.shelfDragHovering = true;
                if (!(root.controller.expanded && root.controller.pocketKind === "home"))
                    root.controller.openPocket("home", { requestKeyboardFocus: false });
            }

            onExited: root.controller.shelfDragHovering = false

            onDropped: drop => {
                root.controller.shelfDragHovering = false;
                const urls = [];
                if (drop.hasUrls && drop.urls) {
                    for (let i = 0; i < drop.urls.length; i++)
                        urls.push(drop.urls[i].toString());
                }
                const text = drop.hasText ? String(drop.text || "") : "";
                if (IslandBuiltinService.addShelfDrop(urls, text) > 0)
                    drop.accept(Qt.CopyAction);
            }
        }

        IslandContentHost {
            id: contentHost

            controller: root.controller
            surfaceColor: root.effectiveSurfaceColor
            freeMode: root.freeMode
            compactFaceOverride: root.compactFaceOverride
            resolveTarget: target => root.resolveTarget(target)
            expandedInset: root.embedded && !root.freeMode ? root.nearInset : 0
            islandX: root.currentVisualX
            islandY: root.currentVisualY
            hostWidth: root.width
            hostHeight: root.height
            dpr: root.dpr
            springTimeConstantMs: root.springTimeConstantMs
            morphProgress: root.morphProgress
            expanded: root.controller.expanded
            pointerInside: root.controller.pointerInside
            activityId: root.controller.activeActivity
            foreground: root.surfaceForeground
            liveCompactComponent: compactLiveComponent
            liveExpandedComponent: expandedLiveComponent
            homeCompactComponent: compactHomeComponent
            homeExpandedComponent: expandedHomeComponent
            mediaCompactComponent: compactMediaComponent
            mediaExpandedComponent: expandedMediaComponent
            launcherCompactComponent: compactLauncherComponent
            launcherExpandedComponent: expandedLauncherComponent
            controlCenterCompactComponent: compactControlCenterComponent
            controlCenterExpandedComponent: expandedControlCenterComponent
            wallpaperCompactComponent: compactWallpaperComponent
            wallpaperExpandedComponent: expandedWallpaperComponent
            weatherCompactComponent: compactWeatherComponent
            weatherExpandedComponent: expandedWeatherComponent
            wellbeingCompactComponent: compactWellbeingComponent
            wellbeingExpandedComponent: expandedWellbeingComponent
            systemCompactComponent: compactSystemComponent
            systemExpandedComponent: expandedSystemComponent
            notificationCompactComponent: compactNotificationComponent
            notificationExpandedComponent: expandedNotificationComponent
            notificationCenterCompactComponent: compactNotificationCenterComponent
            notificationCenterExpandedComponent: expandedNotificationCenterComponent
            clipboardCompactComponent: compactClipboardComponent
            clipboardExpandedComponent: expandedClipboardComponent
            powerMenuCompactComponent: compactPowerMenuComponent
            powerMenuExpandedComponent: expandedPowerMenuComponent
            profilesCompactComponent: compactProfilesComponent
            profilesExpandedComponent: expandedProfilesComponent
            pocketComponent: pocketFaceComponent
        }

        HoverHandler {
            id: islandHover

            onHoveredChanged: root.updateFittsPointerInside()
            onPointChanged: root.updatePointer(point.scenePosition)
        }

        // Above the content so the face takes focus before the pressed control; a handler on the parent runs after it.
        Item {
            anchors.fill: parent

            PointHandler {
                target: null
                onActiveChanged: {
                    root.controller.pocketInteractionHeld = active;
                    if (active)
                        root.controller.promoteHoverToActive();
                }
            }
        }
    }

    function updateFittsPointerInside() {
        const p = (islandHover.hovered ? islandHover : stripHover).point.scenePosition;
        root.controller.updatePointerInside(islandHover.hovered || stripHover.hovered || root.anyPodHovered, p.x + root.controller.sectionOriginX, p.y + root.controller.sectionOriginY);
    }

    function updatePointer(p) {
        root.controller.pointerMoved(p.x + root.controller.sectionOriginX, p.y + root.controller.sectionOriginY);
    }

    // Fitts zone from the island edge to the screen edge — hover/click count as island.
    // Bounds follow the spring target, never the per-frame value, so the Wayland mask is not
    // rewritten every frame and the strip never shrinks out from under the cursor mid-open.
    Item {
        id: fittsStrip

        readonly property real targetCross: root.isVertical ? motion.targetWidth : motion.targetHeight
        readonly property real span: Math.max(root.descriptorAlong(root.controller.compactTarget), root.isVertical ? motion.targetHeight : motion.targetWidth)
        readonly property real edgeGap: root.farEdge ? Math.max(0, root.crossExtent - (root.targetCrossPos + targetCross)) : Math.max(0, root.targetCrossPos)
        readonly property real alongPos: Math.round((root.alongExtent - span) / 2 + motion.targetOffsetAlong)
        readonly property real crossPos: root.farEdge ? root.targetCrossPos + targetCross : 0

        x: root.isVertical ? crossPos : alongPos
        y: root.isVertical ? alongPos : crossPos
        width: root.isVertical ? edgeGap : span
        height: root.isVertical ? span : edgeGap
        visible: !root.freeMode && !root.embedded && edgeGap > 0 && span > 0

        HoverHandler {
            id: stripHover

            onHoveredChanged: root.updateFittsPointerInside()
            onPointChanged: root.updatePointer(point.scenePosition)
        }

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            onPressed: mouse => mouse.accepted = root.acceptsClick(mouse.button)
            onClicked: mouse => root.handleClick(mouse.button, mouse.modifiers)
            onWheel: wheel => {
                if (root.compactMediaGestureActive && root.controller.handleMediaWheel(wheel))
                    return;
                root.scrollWheel(wheel);
                wheel.accepted = true;
            }
        }
    }

    // crossExtent is the band here, so the overhang is how far the sheet has left the bar.
    readonly property real embeddedOverhang: !root.embedded || root.chromeless ? 0 : Math.max(0, root.farEdge ? -(root.isVertical ? root.currentVisualX : root.currentVisualY) : (root.isVertical ? root.currentVisualX + root.currentVisualWidth : root.currentVisualY + root.currentVisualHeight) - root.crossExtent)
    readonly property real joinRadius: root.notch ? root.notchRadius : Math.min(Theme.connectedCornerRadius, root.embeddedOverhang)
    // Clamp flare depth against the live body size too so GothCorner stays locked to NotchContourOutline during spring undershoot.
    readonly property real joinCrossRadius: {
        if (!root.notch)
            return root.joinRadius;
        const bodyFarCorner = root.isVertical
            ? Math.max(root.farEdge ? island.topLeftRadius : island.topRightRadius, root.farEdge ? island.bottomLeftRadius : island.bottomRightRadius)
            : Math.max(root.farEdge ? island.topLeftRadius : island.bottomLeftRadius, root.farEdge ? island.topRightRadius : island.bottomRightRadius);
        const bodyCross = root.isVertical ? island.width : island.height;
        const visibleCross = root.isVertical ? (root.farEdge ? root.crossExtent - island.x : island.x + island.width) : (root.farEdge ? root.crossExtent - island.y : island.y + island.height);
        if (root.controller.popupMode && Math.abs(visibleCross - bodyCross) > 0.5)
            return 0;
        const compactLimit = root.controller.compactFaceThickness - Math.min(root.controller.compactFaceThickness / 2, root.controller.pillRadius);
        return Math.max(0, Math.min(root.joinRadius, compactLimit, bodyCross - bodyFarCorner, visibleCross - bodyFarCorner));
    }
    // Where the join corners sit: the band's inner edge when embedded, the screen edge for a notch.
    readonly property real joinCross: root.notch === root.farEdge ? root.crossExtent : 0
    readonly property var joinCorners: joinChrome.item ? [joinChrome.item.leadingCorner, joinChrome.item.trailingCorner] : []

    // A Loader, not visible:, so islands and dots skip these per-frame motion bindings.
    Loader {
        id: joinChrome

        active: (root.embedded && !root.chromeless) || root.notch
        z: island.z - 1
        sourceComponent: Item {
            readonly property alias leadingCorner: leadingCorner
            readonly property alias trailingCorner: trailingCorner

            Loader {
                active: root.embedded
                sourceComponent: Item {
                    id: overhangClip
                    readonly property real shadowPad: root.shadowEnabled ? Theme.elevationRenderPadding(Theme.elevationLevel2, root.effectiveShadowDirection, Theme.spacingXS, Theme.spacingS, Theme.spacingL) : 0

                    visible: root.embeddedOverhang > 0
                    clip: true
                    x: root.isVertical ? (root.farEdge ? -root.embeddedOverhang - shadowPad : root.crossExtent) : -shadowPad
                    y: root.isVertical ? -shadowPad : (root.farEdge ? -root.embeddedOverhang - shadowPad : root.crossExtent)
                    width: root.isVertical ? root.embeddedOverhang + shadowPad : root.width + 2 * shadowPad
                    height: root.isVertical ? root.height + 2 * shadowPad : root.embeddedOverhang + shadowPad

                    Loader {
                        anchors.fill: overhang
                        active: root.shadowEnabled
                        sourceComponent: shadowComponent
                    }

                    MorphSurface {
                        id: overhang

                        motion: root.surfaceMotion
                        visible: !root.ownColor
                        x: root.currentVisualX - overhangClip.x
                        y: root.currentVisualY - overhangClip.y
                        width: root.currentVisualWidth
                        height: root.currentVisualHeight
                        color: root.animatedSurfaceColor
                    }
                }
            }

            GothCorner {
                id: leadingCorner

                visible: root.joinRadius > 0 && root.joinCrossRadius > 0
                opacity: island.opacity
                radiusX: root.isVertical ? root.joinCrossRadius : root.joinRadius
                radiusY: root.isVertical ? root.joinRadius : root.joinCrossRadius
                color: root.animatedSurfaceColor
                corner: root.isVertical ? (root.farEdge ? "topLeft" : "topRight") : (root.farEdge ? "topLeft" : "bottomLeft")
                x: root.isVertical ? (root.farEdge ? root.joinCross - radiusX : root.joinCross) : root.currentVisualX - radiusX
                y: root.isVertical ? root.currentVisualY - radiusY : (root.farEdge ? root.joinCross - radiusY : root.joinCross)
            }

            GothCorner {
                id: trailingCorner

                visible: root.joinRadius > 0 && root.joinCrossRadius > 0
                opacity: island.opacity
                radiusX: root.isVertical ? root.joinCrossRadius : root.joinRadius
                radiusY: root.isVertical ? root.joinRadius : root.joinCrossRadius
                color: root.animatedSurfaceColor
                corner: root.isVertical ? (root.farEdge ? "bottomLeft" : "bottomRight") : (root.farEdge ? "topRight" : "bottomRight")
                x: root.isVertical ? (root.farEdge ? root.joinCross - radiusX : root.joinCross) : root.currentVisualX + root.currentVisualWidth
                y: root.isVertical ? root.currentVisualY + root.currentVisualHeight : (root.farEdge ? root.joinCross - radiusY : root.joinCross)
            }
        }
    }

    Loader {
        id: notchOutlineLoader

        active: root.notch && root.effectiveBorderWidth > 0
        opacity: island.opacity
        z: island.z + 1
        sourceComponent: NotchContourOutline {
            edge: root.controller.edge
            bodyWidth: island.width
            bodyHeight: island.height
            flareX: root.isVertical ? root.joinCrossRadius : root.joinRadius
            flareY: root.isVertical ? root.joinRadius : root.joinCrossRadius
            topLeftRadius: island.topLeftRadius
            topRightRadius: island.topRightRadius
            bottomLeftRadius: island.bottomLeftRadius
            bottomRightRadius: island.bottomRightRadius
            strokeColor: root.effectiveBorderColor
            strokeWidth: root.effectiveBorderWidth
            x: island.x + xOffset
            y: island.y + yOffset
        }
    }

    Repeater {
        id: detachedPodsRepeater

        model: detachedPodModel

        delegate: IslandDetachedPod {
            id: pod

            readonly property var liveEntry: root.controller.stableActivities.find(e => Activities.identity(e) === pod.entryKey) ?? null
            readonly property var resolvedEntry: pod.liveEntry ?? root.detachedPodSnapshots[pod.entryKey] ?? null
            readonly property int leadIdx: root.detachedPodOrder.lead.indexOf(pod.entryKey)
            readonly property int trailIdx: root.detachedPodOrder.trail.indexOf(pod.entryKey)
            readonly property bool isTrail: pod.trailIdx >= 0 || (pod.leadIdx < 0 && pod.resolvedEntry?.position === "right")

            z: island.z - 1
            controller: root.controller
            barBody: root.barBody
            entry: pod.resolvedEntry
            shown: root.detachedPodsActive && pod.liveEntry !== null
            borderEnabled: root.borderEnabled
            shadowEnabled: root.shadowEnabled && !root.embedded
            shadowDirection: root.effectiveShadowDirection
            baseSurfaceColor: root.effectiveSurfaceColor
            defaultBorderColor: root.effectiveBorderColor
            defaultForeground: root.surfaceForeground
            podCross: root.podCross
            crossPos: root.podCrossPos
            morphProgress: root.morphProgress
            reducedMotion: root.reducedMotion
            trackOffset: pod.isTrail ? root.podTrailTrackOffset : root.podLeadTrackOffset
            targetAlong: pod.isTrail ? (root.detachedPodLayout.trailPositions[pod.trailIdx] ?? root.targetAlongPos + root.targetVisualAlong) : (pod.leadIdx >= 0 ? (root.detachedPodLayout.leadPositions[pod.leadIdx] ?? root.targetAlongPos) : root.targetAlongPos)
            tuckedAlong: pod.isTrail ? (root.detachedPodLayout.trailTucked[pod.trailIdx] ?? root.targetAlongPos + root.targetVisualAlong - pod.measuredAlong) : (pod.leadIdx >= 0 ? (root.detachedPodLayout.leadTucked[pod.leadIdx] ?? root.targetAlongPos) : root.targetAlongPos)

            onIsPodHoveredChanged: root.setPodHovered(pod.entryKey, pod.isPodHovered)
            onMeasuredAlongChanged: root.updateDetachedPodSize(pod.entryKey, pod.measuredAlong)
            Component.onCompleted: {
                root.updateDetachedPodSize(pod.entryKey, pod.measuredAlong);
            }
            onRetired: key => root.removeRetiredDetachedPod(key)
        }
    }

    Component {
        id: shadowComponent

        ElevationShadow {
            level: Theme.elevationLevel2
            direction: root.effectiveShadowDirection
            fallbackOffset: Theme.spacingXS
            targetColor: "transparent"
            topLeftRadius: island.topLeftRadius
            topRightRadius: island.topRightRadius
            bottomLeftRadius: island.bottomLeftRadius
            bottomRightRadius: island.bottomRightRadius
        }
    }

    Component {
        id: compactHomeComponent

        HomeCompact {
            controller: root.controller
            systemModel: root.systemModel
            mediaModel: root.mediaModel
            foreground: root.surfaceForeground
        }
    }

    Component {
        id: expandedHomeComponent

        HomeExpanded {
            controller: root.controller
            onWindowRequested: windowName => root.openAfterCollapse(windowName)
            resizeGeometry: root.resizeGeometry
        }
    }

    Component {
        id: compactLiveComponent
        LiveActivityFace {
            controller: root.controller
            activity: root.controller.liveEntry
            foreground: root.activityForeground
        }
    }

    Component {
        id: expandedLiveComponent
        LiveActivityFace {
            controller: root.controller
            activity: root.controller.liveEntry
            foreground: root.activityForeground
            expanded: true
        }
    }

    Component {
        id: compactMediaComponent

        MediaCompact {
            mediaModel: root.mediaModel
            controller: root.controller
            foreground: root.surfaceForeground
        }
    }

    Component {
        id: expandedMediaComponent

        MediaExpanded {
            controller: root.controller
            onWindowRequested: windowName => root.openAfterCollapse(windowName)
            resizeGeometry: root.resizeGeometry
        }
    }

    Component {
        id: compactLauncherComponent

        DestinationCompact {
            id: launcherFace

            readonly property var launcherEntry: SettingsData.barWidgetEntry(root.controller.barConfig, "launcherButton")

            function opt(key) {
                return SettingsData.widgetOption("launcherButton", launcherFace.launcherEntry, key);
            }

            controller: root.controller
            foreground: root.surfaceForeground
            activityId: "launcher"
            label: I18n.tr("Launcher", "island compact face: launcher label")
            leading: LauncherLogo {
                id: faceLogo

                mode: launcherFace.opt("launcherLogoMode")
                size: Math.max(12, Theme.iconSizeSmall + launcherFace.opt("launcherLogoSizeOffset"))
                appsIconColor: faceLogo.resolvedColor
                colorOverride: {
                    const mode = launcherFace.opt("launcherLogoColorOverride") || "surface";
                    return mode === "surface" ? launcherFace.foreground.toString() : mode;
                }
                brightness: launcherFace.opt("launcherLogoBrightness")
                contrast: launcherFace.opt("launcherLogoContrast")
                customPath: launcherFace.opt("launcherLogoCustomPath")
                fallbackToApps: true
            }
        }
    }

    Component {
        id: expandedLauncherComponent

        LauncherExpanded {
            controller: root.controller
            launcherController: root.launcherController
            transientSurfaceTracker: root.launcherTransientSurfaceTracker
            effectiveScreen: root.effectiveScreen
            alignedX: root.targetScreenX + (root.isVertical && !root.farEdge ? root.expandedContentInset : 0)
            alignedY: root.targetScreenY + (!root.isVertical && !root.farEdge ? root.expandedContentInset : 0) + (root.controller.launcherExpandedTarget.faceInset ?? 0)
        }
    }

    Component {
        id: compactControlCenterComponent

        DestinationCompact {
            controller: root.controller
            foreground: root.surfaceForeground
            activityId: "controlcenter"
            iconName: "tune"
            label: I18n.tr("Control Center", "island compact face: control center label")
        }
    }

    Component {
        id: expandedControlCenterComponent

        ControlCenterExpanded {
            controller: root.controller
            onWindowRequested: windowName => root.openAfterCollapse(windowName)
            onScreenshotRequested: mode => root.openAfterCollapse("screenshot", mode)
            effectiveScreen: root.effectiveScreen
            alignedX: root.targetScreenX + (root.isVertical && !root.farEdge ? root.expandedContentInset : 0)
            alignedY: root.targetScreenY + (!root.isVertical && !root.farEdge ? root.expandedContentInset : 0) + (root.controller.controlCenterExpandedTarget.faceInset ?? 0)
            alignedWidth: root.targetVisualWidth - (root.isVertical ? root.expandedContentInset : 0)
            alignedHeight: root.targetVisualHeight - (!root.isVertical ? root.expandedContentInset : 0) - (root.controller.controlCenterExpandedTarget.faceInset ?? 0)
            resizeGeometry: root.resizeGeometry
        }
    }

    Component {
        id: compactWallpaperComponent

        DestinationCompact {
            controller: root.controller
            foreground: root.surfaceForeground
            activityId: "wallpaper"
            iconName: "wallpaper"
            label: I18n.tr("Wallpaper", "island compact face: wallpaper picker label")
        }
    }

    Component {
        id: expandedWallpaperComponent

        WallpaperExpanded {
            controller: root.controller
            onWindowRequested: windowName => root.openAfterCollapse(windowName)
            resizeGeometry: root.resizeGeometry
            effectiveScreen: root.effectiveScreen
        }
    }

    Component {
        id: compactWeatherComponent

        DestinationCompact {
            controller: root.controller
            foreground: root.surfaceForeground
            activityId: "weather"
            iconName: "partly_cloudy_day"
            label: I18n.tr("Weather", "island compact face: weather label")
        }
    }

    Component {
        id: expandedWeatherComponent

        WeatherExpanded {
            controller: root.controller
            onWindowRequested: windowName => root.openAfterCollapse(windowName)
            resizeGeometry: root.resizeGeometry
        }
    }

    Component {
        id: compactWellbeingComponent

        DestinationCompact {
            controller: root.controller
            foreground: root.surfaceForeground
            activityId: "wellbeing"
            iconName: "digital_wellbeing"
            label: I18n.tr("Screen time", "dashboard card and settings card title, time spent in apps")
        }
    }

    Component {
        id: expandedWellbeingComponent

        WellbeingExpanded {
            controller: root.controller
            onWindowRequested: windowName => root.openAfterCollapse(windowName)
            resizeGeometry: root.resizeGeometry
        }
    }

    Component {
        id: compactSystemComponent

        Loader {
            sourceComponent: root.systemModel.levelActivity ? compactSystemLevelComponent : root.systemModel.kind === "breakreminder" ? compactBreakReminderComponent : root.systemModel.kind === "mediaplayback" ? compactMediaPlaybackComponent : compactSystemStateComponent
        }
    }

    Component {
        id: compactMediaPlaybackComponent

        MediaPlaybackCompact {
            systemModel: root.systemModel
            controller: root.controller
            foreground: root.surfaceForeground
        }
    }

    Component {
        id: compactBreakReminderComponent

        BreakReminderCompact {
            systemModel: root.systemModel
            controller: root.controller
            foreground: root.surfaceForeground
        }
    }

    Component {
        id: compactSystemLevelComponent

        SystemLevelCompact {
            systemModel: root.systemModel
            controller: root.controller
            foreground: root.surfaceForeground
            isVertical: root.isVertical
            iconSize: root.controller.compactIconSize
        }
    }

    Component {
        id: compactSystemStateComponent

        SystemStateCompact {
            systemModel: root.systemModel
            controller: root.controller
            foreground: root.surfaceForeground
        }
    }

    Component {
        id: expandedSystemComponent

        SystemLevelExpanded {
            systemModel: root.systemModel
        }
    }

    Component {
        id: compactNotificationComponent

        NotificationCompact {
            foreground: root.activityForeground
            secondaryForeground: Theme.withAlpha(root.activityForeground, Theme.surfaceTextSecondary.a)
            notificationModel: root.notificationModel
            controller: root.controller
            dense: root.controller.compactDense
            iconSize: root.controller.compactIconSize
        }
    }

    Component {
        id: compactNotificationCenterComponent

        DestinationCompact {
            id: notificationCenterFace

            readonly property int unreadCount: NotificationService.notifications.length

            controller: root.controller
            foreground: root.surfaceForeground
            activityId: "notificationcenter"
            iconName: notificationCenterFace.unreadCount > 0 ? "notifications_active" : "notifications"
            label: notificationCenterFace.unreadCount > 0 ? I18n.tr("%1 notifications", "island compact face: unread notification count").arg(notificationCenterFace.unreadCount) : I18n.tr("Notifications", "island compact face: notification center label")
        }
    }

    Component {
        id: expandedNotificationCenterComponent

        NotificationCenterExpanded {
            controller: root.controller
            onWindowRequested: windowName => root.openAfterCollapse(windowName)
            resizeGeometry: root.resizeGeometry
        }
    }

    Component {
        id: compactClipboardComponent

        DestinationCompact {
            controller: root.controller
            foreground: root.surfaceForeground
            activityId: "clipboard"
            iconName: "content_paste"
            label: I18n.tr("Clipboard")
        }
    }

    Component {
        id: expandedClipboardComponent

        ClipboardExpanded {
            controller: root.controller
            transientSurfaceTracker: root.launcherTransientSurfaceTracker
            effectiveScreen: root.effectiveScreen
            alignedX: root.targetScreenX + (root.isVertical && !root.farEdge ? root.expandedContentInset : 0)
            alignedY: root.targetScreenY + (!root.isVertical && !root.farEdge ? root.expandedContentInset : 0) + (root.controller.clipboardExpandedTarget.faceInset ?? 0)
        }
    }

    Component {
        id: compactPowerMenuComponent

        DestinationCompact {
            controller: root.controller
            foreground: root.surfaceForeground
            activityId: "powermenu"
            iconName: "power_settings_new"
            label: I18n.tr("Power menu", "island compact face: power menu label")
        }
    }

    Component {
        id: expandedPowerMenuComponent

        PowerMenuExpanded {
            controller: root.controller
        }
    }

    Component {
        id: compactProfilesComponent

        DestinationCompact {
            controller: root.controller
            foreground: root.surfaceForeground
            activityId: "profiles"
            iconName: "style"
            label: I18n.tr("Profiles", "island compact face: config profile picker label")
        }
    }

    Component {
        id: expandedProfilesComponent

        ProfilePickerExpanded {
            controller: root.controller
            onWindowRequested: windowName => root.openAfterCollapse(windowName)
            resizeGeometry: root.resizeGeometry
            effectiveScreen: root.effectiveScreen
        }
    }

    Component {
        id: expandedNotificationComponent

        NotificationExpanded {
            foreground: root.activityForeground
            secondaryForeground: Theme.withAlpha(root.activityForeground, Theme.surfaceTextSecondary.a)
            bodyForeground: Theme.withAlpha(root.activityForeground, Theme.surfaceTextMedium.a)
            notificationModel: root.notificationModel
        }
    }

    Component {
        id: pocketFaceComponent

        IslandPocketFace {
            controller: root.controller
            systemModel: root.systemModel
            mediaModel: root.mediaModel
            notificationModel: root.notificationModel
            pocketKind: contentHost.displayedPocketKind
            diveSection: contentHost.displayedPocketDiveSection
            pocketEntry: contentHost.displayedPocketEntry
            live: contentHost.pocketFaceOpacity > 0.001 && contentHost.displayedPocketKind !== ""
        }
    }
}
