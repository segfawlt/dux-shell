pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Modules.DIsland.Activities
import "../../Common/FluidGeometry.js" as FluidGeometry
import "../../Common/IslandGoodies.js" as Goodies

Item {
    id: root

    x: snap(parent.x) - parent.x
    y: snap(parent.y) - parent.y
    width: snap(parent.x + parent.width) - snap(parent.x)
    height: snap(parent.y + parent.height) - snap(parent.y)
    clip: true

    required property var controller
    required property real islandX
    required property real islandY
    required property real hostWidth
    required property real hostHeight
    required property real dpr
    required property real springTimeConstantMs
    required property real morphProgress
    required property bool expanded
    required property bool pointerInside
    required property string activityId
    // The colour painted behind the faces, so edge fades blend into it.
    required property color surfaceColor
    property bool freeMode: false
    property Component compactFaceOverride: null
    // Hosted islands fold the slot anchor into every target; the face must pin to the same resolved slot.
    property var resolveTarget: target => target
    // Embedded sheets grow by this on the near edge; the face keeps its content size below the fold.
    property real expandedInset: 0
    property color foreground: Theme.surfaceText
    required property Component liveCompactComponent
    required property Component liveExpandedComponent
    required property Component homeCompactComponent
    required property Component homeExpandedComponent
    required property Component mediaCompactComponent
    required property Component mediaExpandedComponent
    required property Component launcherCompactComponent
    required property Component launcherExpandedComponent
    required property Component controlCenterCompactComponent
    required property Component controlCenterExpandedComponent
    required property Component wallpaperCompactComponent
    required property Component wallpaperExpandedComponent
    required property Component weatherCompactComponent
    required property Component weatherExpandedComponent
    required property Component wellbeingCompactComponent
    required property Component wellbeingExpandedComponent
    required property Component systemCompactComponent
    required property Component systemExpandedComponent
    required property Component notificationCompactComponent
    required property Component notificationExpandedComponent
    required property Component notificationCenterCompactComponent
    required property Component notificationCenterExpandedComponent
    required property Component clipboardCompactComponent
    required property Component clipboardExpandedComponent
    required property Component powerMenuCompactComponent
    required property Component powerMenuExpandedComponent
    required property Component profilesCompactComponent
    required property Component profilesExpandedComponent
    required property Component pocketComponent

    readonly property string pocketKind: root.controller.pocketKind
    readonly property string surfaceKey: root.pocketKind !== "" ? "pocket:" + root.pocketKind : root.activityId
    readonly property var crossfade: Goodies.asymmetricCrossfade(root.activityFade)

    readonly property real compactFade: root.fadeCompact(root.morphProgress)
    readonly property real expandedFade: root.fadeExpanded(root.morphProgress)
    readonly property real outgoingCompactFade: root.fadeCompact(root.outgoingMorph)
    readonly property real outgoingExpandedFade: root.fadeExpanded(root.outgoingMorph)
    readonly property bool mediaSurfaceActive: root.surfaceActive("media")
    readonly property bool systemSurfaceActive: root.controller.systemActivities.some(id => root.surfaceActive(id))
    readonly property bool outgoingWasPocket: root.outgoingSurfaceKey.startsWith("pocket:")
    readonly property bool pocketToPocket: root.expanded && root.pocketKind !== "" && root.outgoingWasPocket && root.outgoingPocketKind !== root.pocketKind
    readonly property bool showOutgoingPocket: root.pocketToPocket && root.activityFade < 0.35
    readonly property string displayedPocketKind: root.showOutgoingPocket ? root.outgoingPocketKind : root.latchedPocketKind
    readonly property string displayedPocketDiveSection: root.showOutgoingPocket ? root.outgoingPocketDiveSection : root.latchedPocketDiveSection
    readonly property var displayedPocketEntry: root.showOutgoingPocket ? root.outgoingPocketEntry : root.latchedPocketEntry
    // Pinned to the compact target's slot like the faces, so the slots hold still while the island morphs.
    readonly property var stableTarget: root.freeMode ? root.controller.compactTarget : root.resolveTarget(root.controller.compactTarget)
    readonly property real stableLeadPad: root.stableTarget.leadPad ?? 0
    readonly property real stableSpan: (root.controller.isVertical ? stableTarget.height : stableTarget.width) - stableLeadPad - (root.stableTarget.trailPad ?? 0)
    readonly property real stableInset: root.stableTarget.faceInset ?? 0
    readonly property real stableStart: root.freeMode ? ((root.controller.isVertical ? height : width) - stableSpan) / 2 : root.snap(root.slotAlong(stableTarget) + stableLeadPad) - root.snap(root.controller.isVertical ? root.islandY : root.islandX)

    component StableSlots: IslandActivitySlots {
        property real start: 0
        controller: root.controller
        foreground: root.foreground
        width: implicitWidth
        height: implicitHeight
        x: controller.isVertical ? (parent.width - width) / 2 : root.stableStart + start
        y: controller.isVertical ? root.stableStart + start : root.stableInset + (parent.height - root.stableInset - height) / 2
        opacity: root.compactFade
        visible: !root.controller.detachedPodsEnabled && occupied && opacity > 0.001
        enabled: !root.controller.detachedPodsEnabled && opacity >= 0.5
    }

    Loader {
        anchors.fill: parent
        active: !root.controller.detachedPodsEnabled
        sourceComponent: Item {
            anchors.fill: parent
            StableSlots {
                position: "left"
            }
            StableSlots {
                position: "center"
                start: root.controller.stableSlotLengths.left
            }
            StableSlots {
                position: "right"
                start: root.stableSpan - root.controller.stableSlotLengths.right
            }
        }
    }

    function systemOpacity(opacityFor) {
        const incoming = root.controller.isSystemActivity(root.renderedActivity) ? opacityFor(root.renderedActivity) : 0;
        const outgoing = root.controller.isSystemActivity(root.outgoingActivity) ? opacityFor(root.outgoingActivity) : 0;
        return Math.max(incoming, outgoing);
    }

    property string renderedActivity: "home"
    property string outgoingActivity: ""
    property string renderedSurfaceKey: "home"
    property string outgoingSurfaceKey: ""
    property string latchedPocketKind: ""
    property string latchedPocketDiveSection: ""
    property var latchedPocketEntry: null
    property var latchedPocketTarget: null
    property string outgoingPocketKind: ""
    property string outgoingPocketDiveSection: ""
    property var outgoingPocketEntry: null
    property real activityFade: 1
    property real outgoingMorph: 0
    property bool homeExpandedTouched: false

    Keys.onEscapePressed: {
        if (!root.controller.dragPassthrough)
            root.controller.requestCollapse();
    }

    function fadeCompact(morph) {
        return FluidGeometry.compactOpacity(morph);
    }

    function fadeExpanded(morph) {
        return FluidGeometry.expandedOpacity(morph, !root.expanded);
    }

    function surfaceActive(activity) {
        return root.renderedActivity === activity || root.outgoingActivity === activity;
    }

    function compactOpacity(activity) {
        if (!root.expanded && root.renderedActivity === activity)
            return root.compactFade;
        const incoming = root.renderedActivity === activity ? root.crossfade.inOpacity * root.compactFade : 0;
        const outgoing = root.outgoingActivity === activity ? root.crossfade.outOpacity * root.outgoingCompactFade : 0;
        return Math.max(incoming, outgoing);
    }

    function expandedOpacity(activity) {
        if (!root.expanded) {
            if (root.renderedSurfaceKey === activity && root.outgoingSurfaceKey === "")
                return root.expandedFade;
            if (root.outgoingSurfaceKey === activity && root.outgoingExpandedFade > 0)
                return root.expandedFade;
            return 0;
        }
        const incoming = root.renderedSurfaceKey === activity ? root.crossfade.inOpacity * root.expandedFade : 0;
        const outgoing = root.outgoingSurfaceKey === activity ? root.crossfade.outOpacity * root.outgoingExpandedFade : 0;
        return Math.max(incoming, outgoing);
    }

    readonly property real pocketFaceOpacity: {
        if (!root.expanded) {
            if (root.latchedPocketKind !== "" && (root.outgoingWasPocket || root.renderedSurfaceKey.startsWith("pocket:")))
                return root.expandedFade;
            return 0;
        }
        if (root.pocketToPocket)
            return (root.activityFade < 0.35 ? root.crossfade.outOpacity : Math.max(0, Math.min(1, (root.activityFade - 0.35) / 0.65))) * root.expandedFade;
        if (root.pocketKind !== "")
            return (root.outgoingSurfaceKey !== "" ? root.crossfade.inOpacity : 1) * root.expandedFade;
        if (root.outgoingWasPocket)
            return root.crossfade.outOpacity * root.outgoingExpandedFade;
        return 0;
    }

    readonly property var focusableFaces: ({
            "pocket": pocketFaceLoader,
            "live": liveExpandedLoader,
            "home": homeExpandedLoader,
            "media": mediaExpandedLoader,
            "launcher": launcherExpandedLoader,
            "wallpaper": wallpaperExpandedLoader,
            "weather": weatherExpandedLoader,
            "wellbeing": wellbeingExpandedLoader,
            "notificationcenter": notificationCenterExpandedLoader,
            "clipboard": clipboardExpandedLoader,
            "powermenu": powerMenuExpandedLoader,
            "profiles": profilesExpandedLoader,
            "controlcenter": controlCenterExpandedLoader
        })

    // Faces load async and stay disabled until half faded in, so ExpandedFace calls this again on each ready edge.
    function requestActivityFocus() {
        if (!root.controller.keyboardDismissRequested)
            return;
        const face = root.pocketKind !== "" ? pocketFaceLoader : root.focusableFaces[root.activityId];
        if (!face?.enabled || !face.item || face.item.activeFocus)
            return;
        face.item.focusFace?.();
    }

    function latchPocketState() {
        if (root.pocketKind === "")
            return;
        root.latchedPocketKind = root.pocketKind;
        root.latchedPocketDiveSection = root.controller.pocketDiveSection;
        root.latchedPocketEntry = root.controller.pocketEntry;
        root.latchedPocketTarget = root.controller.pocketTargetFor(root.pocketKind);
    }

    readonly property var currentPocketEntry: root.pocketKind === "live" ? root.controller.pocketEntry : null
    onCurrentPocketEntryChanged: {
        if (root.pocketKind === "live" && root.controller.pocketEntry)
            root.latchedPocketEntry = root.controller.pocketEntry;
    }
    readonly property var currentPocketTarget: root.pocketKind !== "" ? root.controller.pocketTargetFor(root.pocketKind) : null
    onCurrentPocketTargetChanged: {
        if (root.pocketKind !== "" && root.currentPocketTarget)
            root.latchedPocketTarget = root.currentPocketTarget;
    }
    readonly property string currentPocketDiveSection: root.controller.pocketDiveSection
    onCurrentPocketDiveSectionChanged: {
        if (root.pocketKind !== "")
            root.latchedPocketDiveSection = root.currentPocketDiveSection;
    }

    function latchHomeExpanded() {
        if (!homeExpandedTouched && expanded && activityId === "home" && pocketKind === "")
            homeExpandedTouched = true;
    }

    onPointerInsideChanged: {
        if (root.pointerInside && root.pocketKind === "")
            root.homeExpandedTouched = true;
    }

    onExpandedChanged: {
        latchHomeExpanded();
        if (root.expanded)
            return;
        if (activityTransition.running && !root.renderedSurfaceKey.startsWith("pocket:") && root.outgoingWasPocket) {
            activityTransition.stop();
            root.activityFade = 1;
            root.outgoingSurfaceKey = "";
            root.outgoingPocketKind = "";
            root.outgoingPocketDiveSection = "";
            root.outgoingPocketEntry = null;
            root.latchedPocketKind = "";
            root.latchedPocketDiveSection = "";
            root.latchedPocketEntry = null;
            root.latchedPocketTarget = null;
        }
        if (root.expandedFade <= 0.001) {
            root.outgoingSurfaceKey = "";
            root.outgoingPocketKind = "";
            root.outgoingPocketDiveSection = "";
            root.outgoingPocketEntry = null;
        }
    }

    onSurfaceKeyChanged: {
        latchHomeExpanded();
        if (surfaceKey === renderedSurfaceKey) {
            latchPocketState();
            return;
        }
        const prevPocketKind = renderedSurfaceKey.startsWith("pocket:") ? renderedSurfaceKey.slice(7) : "";
        outgoingPocketKind = prevPocketKind;
        outgoingPocketDiveSection = prevPocketKind !== "" ? root.latchedPocketDiveSection : "";
        outgoingPocketEntry = prevPocketKind !== "" ? root.latchedPocketEntry : null;
        latchPocketState();
        outgoingMorph = morphProgress;
        outgoingActivity = renderedActivity;
        outgoingSurfaceKey = renderedSurfaceKey;
        renderedActivity = activityId;
        renderedSurfaceKey = surfaceKey;
        activityFade = 0;
        if (root.expanded) {
            activityTransition.restart();
        } else {
            activityTransition.stop();
            activityFade = 1;
        }
    }

    SequentialAnimation {
        id: activityTransition

        NumberAnimation {
            target: root
            property: "activityFade"
            to: 1
            duration: Math.round(root.springTimeConstantMs * 3.2)
            easing.type: Easing.OutCubic
        }

        ScriptAction {
            script: {
                root.outgoingActivity = "";
                root.outgoingSurfaceKey = "";
                root.outgoingPocketKind = "";
                root.outgoingPocketDiveSection = "";
                root.outgoingPocketEntry = null;
                if (root.pocketKind === "") {
                    root.latchedPocketKind = "";
                    root.latchedPocketDiveSection = "";
                    root.latchedPocketEntry = null;
                    root.latchedPocketTarget = null;
                }
            }
        }
    }

    function snap(value) {
        return Theme.snap(value, root.dpr);
    }

    // Where a resolved target sits at rest, in host coordinates.
    function slotAlong(target) {
        return root.controller.isVertical ? (root.hostHeight - target.height) / 2 + target.offsetAlong : (root.hostWidth - target.width) / 2 + target.offsetAlong;
    }

    function slotCross(target) {
        if (!root.controller.farEdge)
            return target.offsetCross;
        return root.controller.isVertical ? root.hostWidth - target.offsetCross - target.width : root.hostHeight - target.offsetCross - target.height;
    }

    // Pinned to the compact target's own screen slot so the face holds still while the island morphs.
    component CompactFace: Loader {
        required property string activity
        required property Component face
        // A free face only centres in the island, so it skips the anchor-resolved slot every drag event would rebuild.
        readonly property var target: root.freeMode ? root.controller.compactTargetFor(activity) : root.resolveTarget(root.controller.compactTargetFor(activity))
        readonly property bool isVertical: root.controller.isVertical
        readonly property real slotsLength: root.controller.usesDotFace(activity) || root.controller.detachedPodsEnabled ? 0 : root.controller.stableSlotsLength
        readonly property real leadingLength: (root.controller.usesDotFace(activity) || root.controller.detachedPodsEnabled ? 0 : root.controller.stableLeadingLength) + (target.leadPad ?? 0)
        readonly property real padding: (target.leadPad ?? 0) + (target.trailPad ?? 0)
        readonly property real alongPos: !active || root.freeMode ? 0 : root.snap(root.slotAlong(target) + leadingLength) - root.snap(isVertical ? root.islandY : root.islandX)
        readonly property real faceInset: target.faceInset ?? 0
        readonly property real crossPos: !active || root.freeMode ? 0 : root.snap(root.slotCross(target) + faceInset) - root.snap(isVertical ? root.islandX : root.islandY)

        x: root.freeMode ? root.snap((parent.width - (isVertical ? width : target.width)) / 2 + (isVertical ? 0 : leadingLength)) : (isVertical ? crossPos : alongPos)
        y: root.freeMode ? root.snap((parent.height - (isVertical ? target.height : height)) / 2 + (isVertical ? leadingLength : 0)) : (isVertical ? alongPos : crossPos)
        width: isVertical ? target.width : Math.max(root.controller.compactFaceThickness, target.width - slotsLength - padding)
        height: isVertical ? Math.max(root.controller.compactFaceThickness, target.height - slotsLength) : target.height - faceInset
        asynchronous: false
        sourceComponent: root.compactFaceOverride && root.controller.usesDotFace(activity) ? root.compactFaceOverride : face
        opacity: !active ? 0 : root.controller.isSystemActivity(activity) ? root.systemOpacity(root.compactOpacity) : root.compactOpacity(activity)
        visible: opacity > 0.001
        enabled: opacity >= 0.5
    }

    // Pinned to the sheet's settled slot so the content holds still while the island morphs.
    component ExpandedFace: Loader {
        required property string activity
        readonly property var target: root.controller.expandedTargetFor(activity)
        // A hidden face stays put, so a kept-alive sheet is not re-laid out on every move of the pill.
        readonly property bool placed: active && visible
        readonly property var slot: placed ? root.resolveTarget(target) : target
        readonly property bool isVertical: root.controller.isVertical
        readonly property real faceInset: target.faceInset ?? 0
        readonly property real inset: (root.controller.farEdge ? 0 : root.expandedInset) + faceInset
        readonly property real alongPos: !placed ? 0 : root.snap(root.slotAlong(slot)) - root.snap(isVertical ? root.islandY : root.islandX)
        readonly property real crossPos: !placed ? 0 : root.snap(root.slotCross(slot) + inset) - root.snap(isVertical ? root.islandX : root.islandY)

        x: isVertical ? crossPos : alongPos
        y: isVertical ? alongPos : crossPos
        width: target.width
        height: target.height - faceInset
        opacity: !active ? 0 : root.controller.isSystemActivity(activity) ? root.systemOpacity(root.expandedOpacity) : root.expandedOpacity(activity)
        visible: opacity > 0.001
        enabled: opacity >= 0.5
        onEnabledChanged: {
            if (enabled && activity === root.activityId)
                root.requestActivityFocus();
        }
        onItemChanged: {
            if (item && activity === root.activityId)
                root.requestActivityFocus();
        }
        onLoaded: root.controller.markVisualsReady(activity)
    }

    onExpandedFadeChanged: {
        if (!root.expanded && root.expandedFade <= 0.001 && !activityTransition.running) {
            root.outgoingActivity = "";
            root.outgoingSurfaceKey = "";
            root.outgoingPocketKind = "";
            root.outgoingPocketDiveSection = "";
            root.outgoingPocketEntry = null;
            if (root.pocketKind === "") {
                root.latchedPocketKind = "";
                root.latchedPocketDiveSection = "";
                root.latchedPocketEntry = null;
                root.latchedPocketTarget = null;
            }
        }
    }

    Loader {
        id: pocketFaceLoader

        readonly property var target: (root.pocketKind !== "" ? root.controller.pocketTargetFor(root.pocketKind) : root.latchedPocketTarget) ?? root.controller.expandedTarget
        readonly property bool placed: active && visible
        readonly property var slot: placed ? root.resolveTarget(target) : target
        readonly property bool isVertical: root.controller.isVertical
        readonly property real faceInset: target.faceInset ?? 0
        readonly property real inset: (root.controller.farEdge ? 0 : root.expandedInset) + faceInset
        readonly property real alongPos: !placed ? 0 : root.snap(root.slotAlong(slot)) - root.snap(isVertical ? root.islandY : root.islandX)
        readonly property real crossPos: !placed ? 0 : root.snap(root.slotCross(slot) + inset) - root.snap(isVertical ? root.islandX : root.islandY)

        x: isVertical ? crossPos : alongPos
        y: isVertical ? alongPos : crossPos
        width: target.width
        height: target.height - faceInset
        asynchronous: false
        active: root.latchedPocketKind !== "" && (root.pocketKind !== "" || root.pocketFaceOpacity > 0.001)
        opacity: active ? root.pocketFaceOpacity : 0
        visible: opacity > 0.001
        enabled: root.expanded && root.pocketKind !== "" && opacity >= 0.5
        sourceComponent: root.pocketComponent
        onEnabledChanged: {
            if (enabled && root.pocketKind !== "")
                root.requestActivityFocus();
        }
        onItemChanged: {
            if (item && root.pocketKind !== "")
                root.requestActivityFocus();
        }
    }

    CompactFace {
        active: root.surfaceActive("live")
        activity: "live"
        face: root.liveCompactComponent
    }

    ExpandedFace {
        id: liveExpandedLoader

        activity: "live"
        active: root.surfaceActive("live") && ((root.expanded && root.pocketKind === "") || (!root.expanded && !root.outgoingWasPocket && root.expandedFade > 0))
        sourceComponent: root.liveExpandedComponent
    }

    CompactFace {
        active: !root.controller.popupMode
        activity: "home"
        face: root.homeCompactComponent
    }

    ExpandedFace {
        id: homeExpandedLoader

        activity: "home"
        active: root.homeExpandedTouched
        asynchronous: true
        sourceComponent: root.homeExpandedComponent
    }

    CompactFace {
        active: !root.controller.popupMode && root.mediaSurfaceActive
        activity: "media"
        face: root.mediaCompactComponent
    }

    ExpandedFace {
        id: mediaExpandedLoader

        activity: "media"
        active: root.mediaSurfaceActive && ((root.expanded && root.pocketKind === "") || (!root.expanded && !root.outgoingWasPocket && root.expandedFade > 0 && (root.outgoingActivity === "media" || root.outgoingActivity === "")))
        asynchronous: false
        sourceComponent: root.mediaExpandedComponent
    }

    CompactFace {
        active: root.surfaceActive("launcher")
        activity: "launcher"
        face: root.launcherCompactComponent
    }

    ExpandedFace {
        id: launcherExpandedLoader

        activity: "launcher"
        active: root.controller.visualsRequested("launcher")
        asynchronous: true
        sourceComponent: root.launcherExpandedComponent
    }

    CompactFace {
        active: root.surfaceActive("controlcenter")
        activity: "controlcenter"
        face: root.controlCenterCompactComponent
    }

    ExpandedFace {
        id: controlCenterExpandedLoader
        activity: "controlcenter"
        active: root.controller.visualsRequested("controlcenter")
        asynchronous: false
        sourceComponent: root.controlCenterExpandedComponent
    }

    CompactFace {
        active: root.surfaceActive("wallpaper")
        activity: "wallpaper"
        face: root.wallpaperCompactComponent
    }

    ExpandedFace {
        id: wallpaperExpandedLoader

        activity: "wallpaper"
        active: root.controller.visualsRequested("wallpaper")
        asynchronous: true
        sourceComponent: root.wallpaperExpandedComponent
    }

    CompactFace {
        active: root.surfaceActive("weather")
        activity: "weather"
        face: root.weatherCompactComponent
    }

    ExpandedFace {
        id: weatherExpandedLoader

        activity: "weather"
        active: root.controller.visualsRequested("weather")
        asynchronous: true
        sourceComponent: root.weatherExpandedComponent
    }

    CompactFace {
        active: root.surfaceActive("wellbeing")
        activity: "wellbeing"
        face: root.wellbeingCompactComponent
    }

    ExpandedFace {
        id: wellbeingExpandedLoader

        activity: "wellbeing"
        active: root.controller.visualsRequested("wellbeing")
        asynchronous: true
        sourceComponent: root.wellbeingExpandedComponent
    }

    CompactFace {
        active: root.surfaceActive("notificationcenter")
        activity: "notificationcenter"
        face: root.notificationCenterCompactComponent
    }

    ExpandedFace {
        id: notificationCenterExpandedLoader

        activity: "notificationcenter"
        active: root.controller.visualsRequested("notificationcenter")
        asynchronous: true
        sourceComponent: root.notificationCenterExpandedComponent
    }

    CompactFace {
        active: root.surfaceActive("clipboard")
        activity: "clipboard"
        face: root.clipboardCompactComponent
    }

    ExpandedFace {
        id: clipboardExpandedLoader

        activity: "clipboard"
        active: root.controller.visualsRequested("clipboard")
        asynchronous: true
        sourceComponent: root.clipboardExpandedComponent
    }

    CompactFace {
        active: root.surfaceActive("powermenu")
        activity: "powermenu"
        face: root.powerMenuCompactComponent
    }

    ExpandedFace {
        id: powerMenuExpandedLoader

        activity: "powermenu"
        active: root.controller.visualsRequested("powermenu")
        asynchronous: true
        sourceComponent: root.powerMenuExpandedComponent
    }

    CompactFace {
        active: root.surfaceActive("profiles")
        activity: "profiles"
        face: root.profilesCompactComponent
    }

    ExpandedFace {
        id: profilesExpandedLoader

        activity: "profiles"
        active: root.controller.visualsRequested("profiles")
        asynchronous: true
        sourceComponent: root.profilesExpandedComponent
    }

    CompactFace {
        active: root.systemSurfaceActive
        // Pass the active system id so level, state, and media-playback HUDs each size to their own target.
        activity: root.controller.isSystemActivity(root.renderedActivity) ? root.renderedActivity : (root.controller.isSystemActivity(root.outgoingActivity) ? root.outgoingActivity : "volume")
        face: root.systemCompactComponent
    }

    ExpandedFace {
        activity: "volume"
        active: root.systemSurfaceActive && ((root.expanded && root.pocketKind === "") || (!root.expanded && !root.outgoingWasPocket && root.expandedFade > 0))
        asynchronous: false
        sourceComponent: root.systemExpandedComponent
    }

    CompactFace {
        active: root.surfaceActive("notification")
        activity: "notification"
        face: root.notificationCompactComponent
    }

    ExpandedFace {
        activity: "notification"
        active: root.surfaceActive("notification") && ((root.expanded && root.pocketKind === "") || (!root.expanded && !root.outgoingWasPocket && root.expandedFade > 0))
        asynchronous: false
        sourceComponent: root.notificationExpandedComponent
    }
}
