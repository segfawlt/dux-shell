pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Services.Mpris
import Quickshell.Services.Notifications
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Widgets
import qs.Modules.ControlCenter
import qs.Modules.ControlCenter.Details
import qs.Modules.ControlCenter.Widgets
import qs.Modules.DBar.Popouts
import qs.Modules.DBar.Widgets
import qs.Modules.DDash.Media
import qs.Modules.DDash.Weather
import qs.Modules.Notifications as Notifications
import qs.Modules.Notifications.Center
import "../../../Common/QmlUtils.js" as QmlUtils
import "../../../Common/IslandGoodies.js" as Goodies

FocusScope {
    id: root

    required property var controller
    required property var systemModel
    required property var mediaModel
    required property var notificationModel
    required property string pocketKind
    property string diveSection: ""
    property var pocketEntry: null
    property bool live: false
    DeferredAction {
        id: pushHeightAction
        onTriggered: root.pushHeight()
    }

    Component.onDestruction: pushHeightAction.cancel()

    clip: true

    readonly property bool isLivePod: root.pocketKind === "live"
    readonly property var activeEntry: root.pocketEntry ?? root.controller.liveEntry
    readonly property string entrySource: root.activeEntry?.source ?? ""
    readonly property bool activeBuiltInPod: root.entrySource === "timer" || root.entrySource === "recording" || root.entrySource === "drive" || root.entrySource === "screenshot"
    readonly property bool activeTargetPocket: root.controller.expanded && root.pocketKind !== "" && root.pocketKind === root.controller.pocketKind
    readonly property bool pocketOpen: root.activeTargetPocket || root.live
    readonly property real reportedHeight: {
        const item = bodyLoader.item;
        if (!item)
            return 0;
        return Math.ceil(item.implicitHeight || 0);
    }

    function focusFace() {
        const item = bodyLoader.item;
        if (item && typeof item.focusFace === "function")
            return item.focusFace() === true;
        root.forceActiveFocus(Qt.TabFocusReason);
        return true;
    }

    function pushHeight() {
        if (!root.activeTargetPocket)
            return;
        if (root.reportedHeight > 0)
            root.controller.setPocketContentHeight(root.pocketKind, root.reportedHeight, root.activeEntry);
    }

    onReportedHeightChanged: root.pushHeight()
    onPocketKindChanged: pushHeightAction.schedule()
    onActiveTargetPocketChanged: pushHeightAction.schedule()

    Loader {
        id: bodyLoader

        width: parent.width
        height: parent.height
        asynchronous: false
        active: root.pocketKind !== ""
        sourceComponent: {
            switch (root.pocketKind) {
            case "home":
                return homePocket;
            case "media":
                return mediaPocket;
            case "audioOutput":
                return audioOutputPocket;
            case "audioInput":
                return audioInputPocket;
            case "brightness":
                return brightnessPocket;
            case "battery":
                return batteryPocket;
            case "connectivity":
                return connectivityPocket;
            case "dnd":
                return dndPocket;
            case "idleInhibitor":
                return idleInhibitorPocket;
            case "weather":
                return weatherPocket;
            case "notification":
                return notificationPocket;
            case "notifications":
                return notificationsPocket;
            case "live":
                return root.activeBuiltInPod ? builtinLivePocket : pluginLivePocket;
            }
            return null;
        }
        onLoaded: pushHeightAction.schedule()
    }

    Component {
        id: homePocket

        Item {
            id: homeRoot

            readonly property bool calendarWanted: root.pocketOpen && root.pocketKind === "home" && CalendarService.calendarAvailable
            readonly property date todayDate: pocketClock.date
            readonly property var nextEvent: {
                CalendarService.eventsByDate;
                const nowDate = homeRoot.todayDate;
                const today = new Date(nowDate.getFullYear(), nowDate.getMonth(), nowDate.getDate());
                const tomorrow = new Date(today.getTime() + 86400000);
                return Goodies.pickNextAgendaEvent(CalendarService.getEventsForDate(today), CalendarService.getEventsForDate(tomorrow), nowDate.getTime());
            }
            readonly property var shelfItems: IslandBuiltinService.shelfItems
            readonly property bool shelfDragActive: root.controller.shelfDragHovering
            readonly property bool hasClipboardText: String(Quickshell.clipboardText || "").trim().length > 0
            readonly property var timerPresets: [
                { seconds: 60, label: "1m" },
                { seconds: 300, label: "5m" },
                { seconds: 600, label: "10m" },
                { seconds: 900, label: "15m" },
                { seconds: 1500, label: "25m" },
                { seconds: 2700, label: "45m" }
            ]

            property bool timerPickerOpen: false
            property bool _heldTimerPicker: false
            property string copiedItemId: ""
            property bool _shelfDragging: false

            implicitHeight: homeChrome.implicitHeight

            function focusFace() {
                return homeChrome.focusFace();
            }

            function refreshCalendar() {
                if (!homeRoot.calendarWanted)
                    return;
                const nowDate = new Date();
                const start = new Date(nowDate.getFullYear(), nowDate.getMonth(), nowDate.getDate());
                const end = new Date(start.getTime() + 86400000 * 2);
                CalendarService.loadEvents(start, end);
            }

            function formatAgendaSubtitle(ev) {
                if (!ev)
                    return I18n.tr("Open calendar");
                if (ev.allDay)
                    return I18n.tr("All day", "calendar task with no specific time");
                const fmt = SettingsData.use24HourClock ? "HH:mm" : "h:mm AP";
                const startText = Qt.formatDateTime(new Date(ev.startMs), fmt);
                if (ev.inProgress)
                    return startText + " · " + I18n.tr("now", "relative timestamp for the current moment");
                if (ev.isTomorrow)
                    return I18n.tr("Tomorrow") + " · " + startText;
                return startText;
            }

            function pasteToShelf() {
                const text = String(Quickshell.clipboardText || "");
                if (!text.trim())
                    return;
                IslandBuiltinService.addShelfDrop([], text);
            }

            function startShelfDrag(item) {
                if (!item || shelfDragLauncher.dragging)
                    return;
                homeRoot._shelfDragging = true;
                dragGhost.isImage = item.kind === "image";
                dragGhost.imageSource = item.kind === "image" ? item.uri : "";
                dragGhost.previewText = item.label || "";
                const mimeData = item.kind === "text" ? ({
                        "text/plain": item.text,
                        "text/plain;charset=utf-8": item.text
                    }) : ({
                        "text/uri-list": item.uri + "\r\n",
                        "x-special/gnome-copied-files": "copy\n" + item.uri + "\n"
                    });
                shelfDragLauncher.launch(shelfDragHost, dragGhost, mimeData, Qt.point(dragGhost.width / 2, dragGhost.height / 2), () => {
                    homeRoot._shelfDragging = false;
                    return false;
                });
            }

            function copyShelfItem(item) {
                if (!item)
                    return;
                Quickshell.clipboardText = item.kind === "text" ? item.text : item.uri;
                homeRoot.copiedItemId = item.id;
                copyResetTimer.restart();
            }

            function syncTimerHold() {
                const wanted = homeRoot.timerPickerOpen;
                if (wanted === homeRoot._heldTimerPicker)
                    return;
                homeRoot._heldTimerPicker = wanted;
                root.controller.pocketInteractionHeld = wanted;
            }

            onCalendarWantedChanged: {
                if (homeRoot.calendarWanted)
                    homeRoot.refreshCalendar();
            }

            onTimerPickerOpenChanged: homeRoot.syncTimerHold()

            Component.onCompleted: {
                if (homeRoot.calendarWanted)
                    homeRoot.refreshCalendar();
            }

            Component.onDestruction: {
                if (homeRoot._heldTimerPicker) {
                    homeRoot._heldTimerPicker = false;
                    root.controller.pocketInteractionHeld = false;
                }
                if (shelfDragHost.dragPassthrough)
                    root.controller.setDragPassthrough("shelf", false);
            }

            SystemClock {
                id: pocketClock

                precision: SystemClock.Minutes
                enabled: root.pocketOpen && root.pocketKind === "home"
            }

            Timer {
                id: copyResetTimer

                interval: Timing.holdShort
                onTriggered: homeRoot.copiedItemId = ""
            }

            QtObject {
                id: shelfDragHost

                property bool dragPassthrough: false
                onDragPassthroughChanged: root.controller.setDragPassthrough("shelf", dragPassthrough)
            }

            DDragLauncher {
                id: shelfDragLauncher

                width: 1
                height: 1
                visible: true
                opacity: 0
                supportedActions: Qt.CopyAction
            }

            Rectangle {
                id: dragGhost

                property bool isImage: false
                property string imageSource: ""
                property string previewText: ""

                x: -9999
                y: -9999
                visible: true
                opacity: 1
                width: isImage ? Theme.buttonHeightM + Theme.spacingL : Math.min(220, ghostText.implicitWidth + Theme.spacingM * 2)
                height: isImage ? Theme.buttonHeightM + Theme.spacingL : Theme.buttonHeightS
                radius: Theme.cornerRadiusM
                color: Theme.chipSurface
                border.width: Theme.outlineWidth
                border.color: Theme.primary
                clip: true

                Image {
                    anchors.fill: parent
                    anchors.margins: Theme.spacingXS
                    visible: dragGhost.isImage && dragGhost.imageSource !== ""
                    source: dragGhost.imageSource
                    sourceSize.width: dragGhost.width
                    sourceSize.height: dragGhost.height
                    cache: false
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: false
                    smooth: true
                }

                StyledText {
                    id: ghostText

                    anchors.centerIn: parent
                    width: Math.min(200, implicitWidth)
                    visible: !dragGhost.isImage
                    text: dragGhost.previewText
                    textFormat: Text.PlainText
                    color: Theme.surfaceText
                    font.pixelSize: Theme.fontSizeSmall
                    elide: Text.ElideRight
                    maximumLineCount: 1
                }
            }

            IslandPocketChrome {
                id: homeChrome

                anchors.fill: parent
                iconName: "schedule"
                badgeRole: "primary"
                title: Qt.formatDateTime(pocketClock.date, SettingsData.use24HourClock ? "HH:mm" : "h:mm AP")
                subtitle: Qt.formatDateTime(pocketClock.date, "dddd, MMM d")
                diveLabel: I18n.tr("Dashboard")
                onDiveRequested: root.controller.diveFromPocket()
                onCloseRequested: root.controller.requestCollapse()

                Rectangle {
                    id: agendaCard

                    readonly property var ev: homeRoot.nextEvent
                    readonly property bool hasJoin: !!(ev && ev.joinUrl && ev.joinUrl.length > 0)

                    width: parent.width
                    height: Theme.buttonHeightS + Theme.spacingS
                    radius: Theme.cornerRadiusM
                    color: agendaMouse.pressed ? Theme.blend(Theme.chipSurface, Theme.surfaceText, Theme.stateLayerPressed) : (agendaMouse.containsMouse ? Theme.blend(Theme.chipSurface, Theme.surfaceText, Theme.surfaceTextHover.a) : Theme.chipSurface)
                    border.width: Theme.dividerWidth
                    border.color: agendaCard.ev?.inProgress ? Theme.primary : Theme.outlineVariant

                    MouseArea {
                        id: agendaMouse

                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        Accessible.role: Accessible.Button
                        Accessible.name: agendaCard.ev ? agendaCard.ev.title : I18n.tr("No upcoming events")
                        onClicked: root.controller.diveFromPocket()
                    }

                    Row {
                        anchors.left: parent.left
                        anchors.leftMargin: Theme.spacingS
                        anchors.right: joinButton.visible ? joinButton.left : parent.right
                        anchors.rightMargin: Theme.spacingS
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.spacingS

                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Theme.buttonHeightXS
                            height: width
                            radius: width / 2
                            color: agendaCard.ev?.inProgress ? Theme.primaryContainer : Theme.withAlpha(Theme.surfaceText, 0.08)

                            DIcon {
                                anchors.centerIn: parent
                                name: agendaCard.ev ? "calendar_month" : "event_available"
                                size: Theme.iconSizeSmall
                                color: agendaCard.ev?.inProgress ? Theme.onPrimaryContainer : Theme.surfaceTextSecondary
                            }
                        }

                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.max(0, parent.width - Theme.buttonHeightXS - parent.spacing)
                            spacing: 0

                            StyledText {
                                width: parent.width
                                text: agendaCard.ev ? agendaCard.ev.title : I18n.tr("No upcoming events")
                                textFormat: Text.PlainText
                                color: agendaCard.ev ? Theme.surfaceText : Theme.surfaceTextSecondary
                                font.pixelSize: Theme.fontSizeSmall
                                font.weight: Theme.fontWeightMedium
                                elide: Text.ElideRight
                            }

                            StyledText {
                                width: parent.width
                                text: homeRoot.formatAgendaSubtitle(agendaCard.ev)
                                textFormat: Text.PlainText
                                color: agendaCard.ev?.inProgress ? Theme.primary : Theme.surfaceTextSecondary
                                font.pixelSize: Theme.fontSizeXSmall
                                elide: Text.ElideRight
                            }
                        }
                    }

                    DButton {
                        id: joinButton

                        anchors.right: parent.right
                        anchors.rightMargin: Theme.spacingS
                        anchors.verticalCenter: parent.verticalCenter
                        visible: agendaCard.hasJoin
                        variant: "tonal"
                        buttonHeight: Theme.buttonHeightXS
                        iconName: "videocam"
                        iconSize: Theme.iconSizeSmall
                        text: I18n.tr("Join")
                        onClicked: {
                            if (!agendaCard.ev?.joinUrl)
                                return;
                            Qt.openUrlExternally(agendaCard.ev.joinUrl);
                            root.controller.requestCollapse();
                        }
                    }
                }

                Rectangle {
                    id: shelfEmptyCard

                    visible: homeRoot.shelfItems.length === 0
                    width: parent.width
                    height: Theme.buttonHeightS + Theme.spacingS
                    radius: Theme.cornerRadiusM
                    color: homeRoot.shelfDragActive ? Theme.primaryContainer : Theme.chipSurface
                    border.width: homeRoot.shelfDragActive ? Theme.outlineWidth : Theme.dividerWidth
                    border.color: homeRoot.shelfDragActive ? Theme.primary : Theme.outlineVariant

                    Row {
                        anchors.left: parent.left
                        anchors.leftMargin: Theme.spacingS
                        anchors.right: emptyPasteBtn.visible ? emptyPasteBtn.left : parent.right
                        anchors.rightMargin: Theme.spacingS
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.spacingS

                        DIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            name: "move_to_inbox"
                            size: Theme.iconSizeSmall
                            color: homeRoot.shelfDragActive ? Theme.onPrimaryContainer : Theme.surfaceTextSecondary
                        }

                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.max(0, parent.width - Theme.iconSizeSmall - parent.spacing)
                            text: homeRoot.shelfDragActive ? I18n.tr("Drop to hold on shelf") : I18n.tr("Drop files or text to hold")
                            textFormat: Text.PlainText
                            color: homeRoot.shelfDragActive ? Theme.onPrimaryContainer : Theme.surfaceTextSecondary
                            font.pixelSize: Theme.fontSizeSmall
                            elide: Text.ElideRight
                        }
                    }

                    DButton {
                        id: emptyPasteBtn

                        anchors.right: parent.right
                        anchors.rightMargin: Theme.spacingS
                        anchors.verticalCenter: parent.verticalCenter
                        visible: ClipboardService.clipboardAvailable && homeRoot.hasClipboardText
                        variant: "tonal"
                        buttonHeight: Theme.buttonHeightXS
                        text: I18n.tr("Paste")
                        onClicked: homeRoot.pasteToShelf()
                    }
                }

                Rectangle {
                    id: shelfPopulatedCard

                    visible: homeRoot.shelfItems.length > 0
                    width: parent.width
                    height: shelfCol.implicitHeight + Theme.spacingS * 2
                    radius: Theme.cornerRadiusM
                    color: homeRoot.shelfDragActive ? Theme.blend(Theme.chipSurface, Theme.primary, 0.14) : Theme.chipSurface
                    border.width: homeRoot.shelfDragActive ? Theme.outlineWidth : Theme.dividerWidth
                    border.color: homeRoot.shelfDragActive ? Theme.primary : Theme.outlineVariant

                    Column {
                        id: shelfCol

                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: Theme.spacingS
                        spacing: Theme.spacingXS

                        Item {
                            width: parent.width
                            height: Theme.buttonHeightXS

                            StyledText {
                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                                text: I18n.tr("%1 held").arg(homeRoot.shelfItems.length)
                                textFormat: Text.PlainText
                                color: Theme.surfaceTextSecondary
                                font.pixelSize: Theme.fontSizeXSmall
                                font.weight: Theme.fontWeightMedium
                            }

                            Row {
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: Theme.spacingXS

                                DButton {
                                    visible: ClipboardService.clipboardAvailable && homeRoot.hasClipboardText
                                    variant: "text"
                                    buttonHeight: Theme.buttonHeightXS
                                    text: I18n.tr("Paste")
                                    onClicked: homeRoot.pasteToShelf()
                                }

                                DButton {
                                    variant: "text"
                                    buttonHeight: Theme.buttonHeightXS
                                    text: I18n.tr("Clear")
                                    onClicked: IslandBuiltinService.clearShelf()
                                }
                            }
                        }

                        DFlickable {
                            id: shelfFlick

                            width: parent.width
                            height: Theme.buttonHeightXS + Theme.spacingXXS
                            contentWidth: shelfRow.implicitWidth
                            contentHeight: height
                            flickableDirection: Flickable.HorizontalFlick
                            interactive: contentWidth > width + 1
                            clip: true

                            Row {
                                id: shelfRow

                                height: shelfFlick.height
                                spacing: Theme.spacingXS

                                Repeater {
                                    model: homeRoot.shelfItems

                                    Rectangle {
                                        id: shelfChip

                                        required property var modelData
                                        readonly property bool copied: homeRoot.copiedItemId === modelData.id
                                        readonly property string iconName: shelfChip.copied ? "check" : (modelData.kind === "image" ? "image" : (modelData.kind === "text" ? "notes" : "description"))

                                        anchors.verticalCenter: parent.verticalCenter
                                        height: Theme.buttonHeightXS
                                        width: Math.min(188, chipContent.implicitWidth + Theme.spacingS + Theme.spacingXS + chipRemove.width + Theme.spacingXXS)
                                        radius: Theme.cornerRadiusS
                                        color: chipMouse.pressed ? Theme.blend(Theme.chipSurfaceNested, Theme.surfaceText, Theme.stateLayerPressed) : (chipMouse.containsMouse ? Theme.blend(Theme.chipSurfaceNested, Theme.surfaceText, Theme.surfaceTextHover.a) : Theme.chipSurfaceNested)
                                        border.width: Theme.dividerWidth
                                        border.color: shelfChip.copied ? Theme.primary : Theme.outlineVariant

                                        MouseArea {
                                            id: chipMouse

                                            property point pressPos: Qt.point(0, 0)
                                            property bool dragTriggered: false

                                            anchors.left: parent.left
                                            anchors.top: parent.top
                                            anchors.bottom: parent.bottom
                                            anchors.right: chipRemove.left
                                            hoverEnabled: true
                                            acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                                            cursorShape: Qt.OpenHandCursor
                                            onPressed: mouse => {
                                                chipMouse.pressPos = Qt.point(mouse.x, mouse.y);
                                                chipMouse.dragTriggered = false;
                                            }
                                            onPositionChanged: mouse => {
                                                if (!pressed || chipMouse.dragTriggered || !(mouse.buttons & Qt.LeftButton))
                                                    return;
                                                const dx = mouse.x - chipMouse.pressPos.x;
                                                const dy = mouse.y - chipMouse.pressPos.y;
                                                if (dx * dx + dy * dy > 36) {
                                                    chipMouse.dragTriggered = true;
                                                    homeRoot.startShelfDrag(shelfChip.modelData);
                                                }
                                            }
                                            onClicked: mouse => {
                                                if (chipMouse.dragTriggered)
                                                    return;
                                                if (mouse.button === Qt.MiddleButton && shelfChip.modelData.uri) {
                                                    Qt.openUrlExternally(shelfChip.modelData.uri);
                                                    return;
                                                }
                                                homeRoot.copyShelfItem(shelfChip.modelData);
                                            }
                                        }

                                        Row {
                                            id: chipContent

                                            anchors.left: parent.left
                                            anchors.leftMargin: Theme.spacingS
                                            anchors.verticalCenter: parent.verticalCenter
                                            spacing: Theme.spacingXS

                                            DIcon {
                                                anchors.verticalCenter: parent.verticalCenter
                                                name: shelfChip.iconName
                                                size: Theme.iconSizeSmall
                                                color: shelfChip.copied ? Theme.primary : Theme.surfaceTextSecondary
                                            }

                                            StyledText {
                                                anchors.verticalCenter: parent.verticalCenter
                                                width: Math.min(118, implicitWidth)
                                                text: shelfChip.modelData.label || ""
                                                textFormat: Text.PlainText
                                                color: Theme.surfaceText
                                                font.pixelSize: Theme.fontSizeXSmall
                                                font.weight: Theme.fontWeightMedium
                                                wrapMode: Text.NoWrap
                                                maximumLineCount: 1
                                                elide: Text.ElideMiddle
                                            }
                                        }

                                        DActionButton {
                                            id: chipRemove

                                            anchors.right: parent.right
                                            anchors.rightMargin: Theme.spacingXXS
                                            anchors.verticalCenter: parent.verticalCenter
                                            iconName: "close"
                                            buttonSize: Theme.iconSizeSmall + Theme.spacingXS
                                            iconSize: Theme.fontSizeSmall
                                            Accessible.name: I18n.tr("Remove")
                                            onClicked: IslandBuiltinService.removeShelfItem(shelfChip.modelData.id)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                Row {
                    id: toolsRow

                    readonly property real toolWidth: Math.floor((width - spacing * 4) / 5)

                    width: parent.width
                    spacing: Theme.spacingXS

                    Repeater {
                        model: [
                            { id: "screenshot", icon: "crop_free", label: I18n.tr("Shot") },
                            { id: "color", icon: "colorize", label: I18n.tr("Color") },
                            { id: "timer", icon: "timer", label: I18n.tr("Timer") },
                            { id: "clipboard", icon: "content_paste", label: I18n.tr("Clip") },
                            { id: "note", icon: "edit_note", label: I18n.tr("Note") }
                        ]

                        Rectangle {
                            id: toolBtn

                            required property var modelData
                            readonly property bool selected: modelData.id === "timer" && homeRoot.timerPickerOpen
                            readonly property color baseFill: toolBtn.selected ? Theme.primaryContainer : Theme.chipSurface
                            readonly property color fg: toolBtn.selected ? Theme.onPrimaryContainer : Theme.surfaceText

                            width: toolsRow.toolWidth
                            height: Theme.buttonHeightS + Theme.spacingS
                            radius: Theme.cornerRadiusM
                            color: toolMouse.pressed ? Theme.blend(toolBtn.baseFill, toolBtn.fg, Theme.stateLayerPressed) : (toolMouse.containsMouse ? Theme.blend(toolBtn.baseFill, toolBtn.fg, Theme.surfaceTextHover.a) : toolBtn.baseFill)
                            border.width: toolBtn.selected ? 0 : Theme.dividerWidth
                            border.color: Theme.outlineVariant

                            Column {
                                anchors.centerIn: parent
                                spacing: Theme.spacingXXS

                                DIcon {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    name: toolBtn.modelData.icon
                                    size: Theme.iconSizeSmall
                                    color: toolBtn.fg
                                }

                                StyledText {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: toolBtn.modelData.label
                                    textFormat: Text.PlainText
                                    color: toolBtn.selected ? Theme.onPrimaryContainer : Theme.surfaceTextSecondary
                                    font.pixelSize: Theme.fontSizeXSmall
                                    font.weight: Theme.fontWeightMedium
                                }
                            }

                            MouseArea {
                                id: toolMouse

                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                Accessible.role: Accessible.Button
                                Accessible.name: toolBtn.modelData.label
                                onClicked: {
                                    switch (toolBtn.modelData.id) {
                                    case "screenshot":
                                        root.controller.requestDeskWindow("screenshot", "region");
                                        return;
                                    case "color":
                                        root.controller.requestDeskWindow("colorPicker", "");
                                        return;
                                    case "timer":
                                        homeRoot.timerPickerOpen = !homeRoot.timerPickerOpen;
                                        return;
                                    case "clipboard":
                                        root.controller.requestClipboard(false);
                                        return;
                                    case "note":
                                        root.controller.requestDeskWindow("notepad", "");
                                        return;
                                    }
                                }
                            }
                        }
                    }
                }

                Row {
                    visible: homeRoot.timerPickerOpen
                    width: parent.width
                    spacing: Theme.spacingXS

                    Repeater {
                        model: homeRoot.timerPresets

                        DButton {
                            required property var modelData

                            width: Math.floor((parent.width - parent.spacing * (homeRoot.timerPresets.length - 1)) / homeRoot.timerPresets.length)
                            variant: "tonal"
                            buttonHeight: Theme.buttonHeightXS
                            text: modelData.label
                            onClicked: {
                                IslandBuiltinService.startTimer(modelData.seconds, "");
                                homeRoot.timerPickerOpen = false;
                                root.controller.requestCollapse();
                            }
                        }
                    }
                }
            }
        }
    }

    Component {
        id: mediaPocket

        Item {
            id: mediaRoot

            readonly property var player: MprisController.activePlayer
            readonly property string artUrl: TrackArtService.resolvedArtUrl || mediaRoot.player?.trackArtUrl || ""
            readonly property real playerLength: Math.max(0, Number(mediaRoot.player?.length ?? 0))
            readonly property bool canSeek: !!(mediaRoot.player?.canSeek && mediaRoot.playerLength > 0)
            readonly property bool playing: mediaRoot.player?.playbackState === MprisPlaybackState.Playing
            readonly property bool pocketLive: root.live && root.activeTargetPocket
            readonly property bool showLyricsStage: root.pocketOpen && LyricsService.controller.state === "ready" && (LyricsService.controller.synced || LyricsService.controller.plainLines.length > 0)

            implicitHeight: mediaChrome.implicitHeight

            function focusFace() {
                playBtn.forceActiveFocus(Qt.TabFocusReason);
                return true;
            }

            LyricsSubscription {
                active: root.pocketOpen && root.pocketKind === "media" && !!mediaRoot.player && LyricsService.controller.available
            }

            Loader {
                anchors.fill: parent
                active: root.pocketOpen && MediaOptions.albumArtBackdrop && !!mediaRoot.player

                sourceComponent: MediaArtBackdrop {
                    radius: Theme.cornerRadiusL
                    activePlayer: mediaRoot.player
                    artOpacity: 0.45
                    surfaceTint: 0.52
                }
            }

            IslandPocketChrome {
                id: mediaChrome

                anchors.fill: parent
                headerVisible: false
                scrollable: false
                bodySpacing: Theme.spacingS
                onDiveRequested: root.controller.diveFromPocket()
                onCloseRequested: root.controller.requestCollapse()

                Item {
                    width: parent.width
                    height: Math.max(Theme.buttonHeightM, titleCol.implicitHeight)

                    Item {
                        id: diveTarget

                        anchors.left: parent.left
                        anchors.right: transportRow.left
                        anchors.rightMargin: Theme.spacingS
                        anchors.verticalCenter: parent.verticalCenter
                        height: parent.height

                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: -Theme.spacingXXS
                            radius: Theme.cornerRadiusM
                            color: diveMouse.pressed ? Theme.withAlpha(Theme.surfaceText, Theme.stateLayerPressed) : (diveMouse.containsMouse ? Theme.withAlpha(Theme.surfaceText, Theme.surfaceTextHover.a) : "transparent")
                        }

                        MediaArtwork {
                            id: pocketArt

                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            width: Theme.buttonHeightM
                            height: Theme.buttonHeightM
                            artUrl: mediaRoot.artUrl
                            cornerRadius: Theme.cornerRadiusM
                        }

                        Column {
                            id: titleCol

                            anchors.left: pocketArt.right
                            anchors.leftMargin: Theme.spacingM
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: Theme.spacingXXS

                            StyledText {
                                width: parent.width
                                text: mediaRoot.player?.trackTitle || I18n.tr("Unknown Title")
                                textFormat: Text.PlainText
                                color: Theme.surfaceText
                                font.pixelSize: Theme.fontSizeMedium
                                font.weight: Theme.fontWeightBold
                                elide: Text.ElideRight
                            }

                            StyledText {
                                width: parent.width
                                text: mediaRoot.player?.trackArtist || I18n.tr("Unknown Artist")
                                textFormat: Text.PlainText
                                color: Theme.surfaceTextSecondary
                                font.pixelSize: Theme.fontSizeSmall
                                elide: Text.ElideRight
                            }
                        }

                        MouseArea {
                            id: diveMouse

                            anchors.fill: parent
                            anchors.margins: -Theme.spacingXXS
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            Accessible.role: Accessible.Button
                            Accessible.name: I18n.tr("Media")
                            onClicked: root.controller.diveFromPocket()
                        }
                    }

                    Row {
                        id: transportRow

                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.spacingXXS

                        MediaTransportButton {
                            anchors.verticalCenter: parent.verticalCenter
                            mediaAction: "previous"
                            width: Theme.buttonHeightXS
                            height: Theme.buttonHeightXS
                            buttonSize: Theme.buttonHeightXS
                            iconSize: Theme.iconSizeSmall
                            round: true
                            variant: "standard"
                            iconColor: Theme.surfaceText
                            enabled: mediaRoot.player?.canGoPrevious ?? false
                            playing: mediaRoot.playing
                        }

                        MediaTransportButton {
                            id: playBtn

                            anchors.verticalCenter: parent.verticalCenter
                            mediaAction: "play"
                            width: Theme.buttonHeightS
                            height: Theme.buttonHeightS
                            buttonSize: Theme.buttonHeightS
                            iconSize: Theme.iconSizeSmall
                            round: false
                            variant: "filled"
                            iconColor: MediaAccentService.onAccentContainer
                            containerColor: MediaAccentService.accentContainer
                            contentColor: MediaAccentService.onAccentContainer
                            enabled: mediaRoot.player?.canTogglePlaying ?? false
                            playing: mediaRoot.playing
                        }

                        MediaTransportButton {
                            anchors.verticalCenter: parent.verticalCenter
                            mediaAction: "next"
                            width: Theme.buttonHeightXS
                            height: Theme.buttonHeightXS
                            buttonSize: Theme.buttonHeightXS
                            iconSize: Theme.iconSizeSmall
                            round: true
                            variant: "standard"
                            iconColor: Theme.surfaceText
                            enabled: mediaRoot.player?.canGoNext ?? false
                            playing: mediaRoot.playing
                        }
                    }
                }

                LyricsOverlay {
                    id: pocketLyrics

                    width: parent.width
                    height: Theme.buttonHeightM * 2 + Theme.spacingM
                    visible: mediaRoot.showLyricsStage
                    live: mediaRoot.pocketLive
                    lyrics: LyricsService.controller
                    pocketMode: true
                    pocketLeadFontSize: Theme.fontSizeLarge
                    radius: 0
                    backgroundColor: "transparent"
                }

                Row {
                    LayoutMirroring.enabled: false
                    LayoutMirroring.childrenInherit: true
                    width: parent.width
                    spacing: Theme.spacingS
                    visible: mediaRoot.canSeek

                    MediaTimeLabel {
                        id: elapsedLabel

                        readonly property int seconds: Math.max(0, Math.floor((seekbar.value || 0) * mediaRoot.playerLength))

                        anchors.verticalCenter: parent.verticalCenter
                        horizontalAlignment: Text.AlignLeft
                        reserveText: totalLabel.text
                        text: Math.floor(seconds / 60) + ":" + (seconds % 60 < 10 ? "0" : "") + (seconds % 60)
                    }

                    DSeekbar {
                        id: seekbar

                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.max(0, parent.width - elapsedLabel.width - totalLabel.width - parent.spacing * 2)
                        visible: mediaRoot.canSeek
                        live: mediaRoot.pocketLive
                        waveTickInterval: Timing.slowTick
                        activePlayer: mediaRoot.player
                        stableLength: mediaRoot.playerLength
                        accentColor: MediaAccentService.accent
                        focusRingColor: MediaAccentService.focusRing
                        showHandle: true
                        handleSize: 10
                        handleDragWidth: 4
                        handleDragHeight: 16
                    }

                    MediaTimeLabel {
                        id: totalLabel

                        anchors.verticalCenter: parent.verticalCenter
                        horizontalAlignment: Text.AlignRight
                        text: {
                            const s = Math.max(0, Math.floor(mediaRoot.playerLength));
                            return Math.floor(s / 60) + ":" + (s % 60 < 10 ? "0" : "") + (s % 60);
                        }
                    }
                }

                MediaVolumeSlider {
                    width: parent.width
                    size: "xs"
                    visible: mediaRoot.player?.volumeSupported ?? false
                    volume: mediaRoot.player?.volume ?? 0
                    onVolumeChangedByUser: nextVol => {
                        if (!mediaRoot.player)
                            return;
                        SessionData.suppressOSDTemporarily();
                        mediaRoot.player.volume = nextVol;
                    }
                    onMuteRequested: {
                        if (!mediaRoot.player)
                            return;
                        SessionData.suppressOSDTemporarily();
                        mediaRoot.player.volume = mediaRoot.player.volume > 0 ? 0 : 1;
                    }
                }
            }
        }
    }

    Component {
        id: audioOutputPocket

        IslandPocketChrome {
            id: outChrome

            readonly property bool isMediaVolume: root.systemModel.kind === "mediavolume"
            readonly property var pinnedOutputs: QmlUtils.normalizePinList((CacheData.audioOutputDevicePins || {})["preferredOutput"])
            readonly property var outputDevices: {
                const hidden = SessionData.hiddenOutputDeviceNames ?? [];
                const nodes = AudioService.allNodes.filter(node => node.audio && node.isSink && !node.isStream && !hidden.includes(node.name));
                const pinned = outChrome.pinnedOutputs;
                return nodes.sort((a, b) => {
                    const pinOrder = QmlUtils.comparePinOrder(pinned, a.name, b.name);
                    if (pinOrder !== 0)
                        return pinOrder;
                    return Number(b === AudioService.sink) - Number(a === AudioService.sink);
                }).slice(0, 4);
            }

            iconName: AudioService.sinkVolumeIconName
            badgeRole: AudioService.sink?.audio?.muted ? "error" : "primary"
            title: I18n.tr("Audio Output")
            diveLabel: I18n.tr("Control Center")
            onDiveRequested: root.controller.diveFromPocket()
            onCloseRequested: root.controller.requestCollapse()

            CcGroup {
                AudioSliderRow {
                    node: AudioService.sink
                    maxVolume: AudioService.sinkMaxVolume
                    playFeedback: true
                }
            }

            CcGroup {
                visible: outChrome.isMediaVolume && (MprisController.activePlayer?.volumeSupported ?? false)

                MediaVolumeSlider {
                    width: parent.width
                    size: "xs"
                    volume: MprisController.activePlayer?.volume ?? 0
                    onVolumeChangedByUser: nextVol => {
                        if (!MprisController.activePlayer)
                            return;
                        SessionData.suppressOSDTemporarily();
                        MprisController.activePlayer.volume = nextVol;
                    }
                    onMuteRequested: {
                        if (!MprisController.activePlayer)
                            return;
                        SessionData.suppressOSDTemporarily();
                        MprisController.activePlayer.volume = MprisController.activePlayer.volume > 0 ? 0 : 1;
                    }
                }
            }

            CcGroup {
                visible: sinkRepeater.count > 0

                Repeater {
                    id: sinkRepeater

                    model: outChrome.outputDevices

                    CcListRow {
                        required property var modelData

                        iconName: AudioService.sinkIcon(modelData)
                        title: AudioService.displayName(modelData)
                        subtitle: active ? I18n.tr("Active") : I18n.tr("Available")
                        active: modelData === AudioService.sink
                        clickable: true
                        onClicked: {
                            if (modelData?.name)
                                AudioService.setDefaultSinkByName(modelData.name);
                        }
                    }
                }
            }

            DButton {
                visible: outChrome.isMediaVolume && root.controller.mediaAvailable
                variant: "tonal"
                buttonHeight: Theme.buttonHeightXS
                iconName: "music_note"
                iconSize: Theme.iconSizeSmall
                text: I18n.tr("Media")
                onClicked: root.controller.openPocket("media", { requestKeyboardFocus: true })
            }
        }
    }

    Component {
        id: audioInputPocket

        IslandPocketChrome {
            id: inChrome

            readonly property var pinnedInputs: QmlUtils.normalizePinList((CacheData.audioInputDevicePins || {})["preferredInput"])
            readonly property var captureBadges: {
                if (!root.pocketOpen || root.pocketKind !== "audioInput")
                    return [];
                const items = [];
                if (CompositorService.isNiri) {
                    for (const cast of NiriService.casts || []) {
                        if (!cast?.is_active)
                            continue;
                        const label = String(cast.target?.window?.app_id || cast.target?.window?.title || cast.target?.output || I18n.tr("Display")).trim();
                        if (label)
                            items.push({ icon: "screen_share", label: label, role: "error" });
                    }
                }
                if (AudioService.pipewireReady) {
                    for (const node of AudioService.pipewireNodes || []) {
                        if (!node?.ready)
                            continue;
                        const cls = node.properties?.["media.class"] || "";
                        const app = String(node.properties?.["application.name"] || node.properties?.["media.name"] || node.name || "").trim();
                        if (!app)
                            continue;
                        if (cls === "Stream/Input/Audio" && !node.audio?.muted && !PrivacyService.looksLikeSystemVirtualMic(node.name, node.properties || {}))
                            items.push({ icon: "mic", label: app, role: "warning" });
                        else if (cls === "Stream/Input/Video" && node.properties?.["media.role"] !== "Screen" && node.properties?.["stream.is-live"] === "true")
                            items.push({ icon: "camera_video", label: app, role: "error" });
                    }
                }
                return items.slice(0, 4);
            }
            readonly property var inputDevices: {
                const hidden = SessionData.hiddenInputDeviceNames ?? [];
                const nodes = AudioService.allNodes.filter(node => node.audio && !node.isSink && !node.isStream && !hidden.includes(node.name));
                const pinned = inChrome.pinnedInputs;
                return nodes.sort((a, b) => {
                    const pinOrder = QmlUtils.comparePinOrder(pinned, a.name, b.name);
                    if (pinOrder !== 0)
                        return pinOrder;
                    return Number(b === AudioService.source) - Number(a === AudioService.source);
                }).slice(0, 3);
            }

            Ref {
                service: PrivacyService
                active: root.pocketOpen && root.pocketKind === "audioInput"
            }

            iconName: AudioService.source?.audio?.muted ? "mic_off" : "mic"
            badgeRole: PrivacyService.cameraActive ? "error" : (PrivacyService.microphoneActive ? "warning" : "primary")
            title: PrivacyService.cameraActive && !PrivacyService.microphoneActive ? I18n.tr("Camera") : I18n.tr("Audio Input")
            diveLabel: I18n.tr("Control Center")
            onDiveRequested: root.controller.diveFromPocket()
            onCloseRequested: root.controller.requestCollapse()

            Flow {
                width: parent.width
                spacing: Theme.spacingXS
                visible: inChrome.captureBadges.length > 0

                Repeater {
                    model: inChrome.captureBadges

                    Rectangle {
                        required property var modelData

                        height: Theme.buttonHeightXXS
                        width: badgeRow.implicitWidth + Theme.spacingM
                        radius: height / 2
                        color: modelData.role === "error" ? Theme.errorContainer : Theme.blend(Theme.chipSurface, Theme.warning, 0.25)
                        border.width: Theme.dividerWidth
                        border.color: modelData.role === "error" ? Theme.withAlpha(Theme.error, 0.45) : Theme.withAlpha(Theme.warning, 0.45)

                        Row {
                            id: badgeRow

                            anchors.centerIn: parent
                            spacing: Theme.spacingXS

                            DIcon {
                                anchors.verticalCenter: parent.verticalCenter
                                name: modelData.icon
                                size: Theme.iconSizeSmall
                                color: modelData.role === "error" ? Theme.onErrorContainer : Theme.surfaceText
                            }

                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                text: modelData.label
                                textFormat: Text.PlainText
                                color: modelData.role === "error" ? Theme.onErrorContainer : Theme.surfaceText
                                font.pixelSize: Theme.fontSizeSmall
                                font.weight: Theme.fontWeightMedium
                            }
                        }
                    }
                }
            }

            DButton {
                readonly property bool micMuted: AudioService.source?.audio?.muted ?? false

                visible: !!AudioService.source?.audio
                width: parent.width
                buttonHeight: Theme.buttonHeightS
                variant: micMuted ? "filled" : "tonal"
                danger: micMuted
                iconName: micMuted ? "mic_off" : "mic"
                iconSize: Theme.iconSizeSmall
                text: micMuted ? I18n.tr("Unmute") : I18n.tr("Mute")
                onClicked: {
                    SessionData.suppressOSDTemporarily();
                    AudioService.toggleMicMute();
                }
            }

            CcGroup {
                visible: !!AudioService.source?.audio

                AudioSliderRow {
                    node: AudioService.source
                    isInput: true
                }
            }

            CcGroup {
                visible: inputRepeater.count > 0

                Repeater {
                    id: inputRepeater

                    model: inChrome.inputDevices

                    CcListRow {
                        required property var modelData

                        iconName: (modelData?.name ?? "").includes("bluez") || (modelData?.name ?? "").includes("usb") ? "headset" : "mic"
                        title: AudioService.displayName(modelData)
                        subtitle: active ? I18n.tr("Active") : I18n.tr("Available")
                        active: modelData === AudioService.source
                        clickable: true
                        onClicked: {
                            if (modelData?.name)
                                AudioService.setDefaultSourceByName(modelData.name);
                        }
                    }
                }
            }
        }
    }

    Component {
        id: brightnessPocket

        IslandPocketChrome {
            iconName: "brightness_6"
            badgeRole: "primary"
            title: I18n.tr("Brightness")
            diveLabel: I18n.tr("Control Center")
            onDiveRequested: root.controller.diveFromPocket()
            onCloseRequested: root.controller.requestCollapse()

            CcGroup {
                BrightnessSliderRow {
                    screenName: root.controller.screen?.name ?? ""
                    onExpandClicked: root.controller.diveFromPocket()
                }
            }

            CcGroup {
                CcToggleRow {
                    visible: NightModeService.automationAvailable
                    iconName: NightModeService.nightModeEnabled ? "nightlight" : "dark_mode"
                    text: I18n.tr("Night mode")
                    checked: NightModeService.nightModeEnabled || false
                    onToggled: NightModeService.toggleNightMode()
                }

                CcToggleRow {
                    iconName: "contrast"
                    text: I18n.tr("Dark mode")
                    checked: !SessionData.isLightMode
                    onToggled: {
                        Theme.screenTransition();
                        Theme.setLightMode(!SessionData.isLightMode);
                    }
                }
            }
        }
    }

    Component {
        id: batteryPocket

        IslandPocketChrome {
            Ref {
                service: BatteryService
                active: root.pocketOpen && root.pocketKind === "battery"
            }

            iconName: BatteryService.getBatteryIcon()
            badgeRole: BatteryService.isLowBattery && !BatteryService.isCharging ? "error" : "primary"
            title: I18n.tr("Battery")
            diveLabel: I18n.tr("Control Center")
            onDiveRequested: root.controller.diveFromPocket()
            onCloseRequested: root.controller.requestCollapse()

            Row {
                width: parent.width
                spacing: Theme.spacingM

                BatteryMeter {
                    anchors.verticalCenter: parent.verticalCenter
                    thickness: Theme.iconSizeLarge
                    meterStyle: root.controller.batteryStyle
                    colorMode: root.controller.barConfig?.batteryColorMode ?? SettingsData.barConfigDefault("batteryColorMode")
                    foreground: Theme.surfaceText
                }

                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.max(0, parent.width - Theme.iconSizeLarge - parent.spacing)
                    spacing: Theme.spacingXXS

                    StyledText {
                        width: parent.width
                        text: BatteryService.batteryAvailable ? Math.round(BatteryService.displayBatteryLevel) + "%" : I18n.tr("Battery")
                        color: Theme.surfaceText
                        font.pixelSize: Theme.fontSizeXLarge
                        font.weight: Theme.fontWeightMedium
                    }

                    StyledText {
                        width: parent.width
                        text: {
                            const status = BatteryService.isCharging ? I18n.tr("Charging") : (BatteryService.isPluggedIn ? I18n.tr("Plugged in") : I18n.tr("Discharging"));
                            const seconds = BatteryService.estimatedSeconds();
                            return seconds > 0 ? status + " · " + BatteryService.formatTimeRemaining() : status;
                        }
                        color: Theme.surfaceTextSecondary
                        font.pixelSize: Theme.fontSizeSmall
                        elide: Text.ElideRight
                    }
                }
            }

            BatteryPowerProfile {
                width: parent.width
                active: root.pocketOpen && root.pocketKind === "battery"
            }
        }
    }

    Component {
        id: connectivityPocket

        IslandPocketChrome {
            id: connChrome

            readonly property var pairedDevices: {
                if (!BluetoothService.available || !BluetoothService.devices)
                    return [];
                const list = BluetoothService.devices.values || [];
                return list.filter(d => d && (d.paired || d.connected)).sort((a, b) => Number(b.connected) - Number(a.connected)).slice(0, 4);
            }

            readonly property bool networkCredentialsRequested: NetworkService.credentialsRequested
            onNetworkCredentialsRequestedChanged: {
                if (connChrome.networkCredentialsRequested && root.live)
                    root.controller.requestCollapse();
            }

            Ref {
                service: TailscaleService
                active: root.pocketOpen && root.pocketKind === "connectivity" && DMSService.capabilities.includes("tailscale")
            }

            iconName: root.diveSection === "bluetooth" ? "bluetooth" : "wifi"
            badgeRole: "primary"
            title: root.diveSection === "bluetooth" ? I18n.tr("Bluetooth") : I18n.tr("Wi-Fi")
            diveLabel: I18n.tr("Control Center")
            onDiveRequested: root.controller.diveFromPocket()
            onCloseRequested: root.controller.requestCollapse()

            CcGroup {
                CcToggleRow {
                    visible: NetworkService.wifiAvailable && NetworkService.networkAvailable
                    iconName: NetworkService.wifiEnabled ? NetworkService.wifiSignalIcon : "wifi_off"
                    text: I18n.tr("Wi-Fi")
                    description: NetworkService.wifiConnected ? (NetworkService.currentWifiSSID || I18n.tr("Connected")) : (NetworkService.wifiEnabled ? I18n.tr("Disconnected") : I18n.tr("Off"))
                    checked: NetworkService.wifiEnabled
                    onToggled: {
                        if (!NetworkService.wifiToggling && !NetworkService.isWifiConnecting)
                            NetworkService.toggleWifiRadio();
                    }
                }

                CcToggleRow {
                    visible: BluetoothService.available
                    iconName: BluetoothService.connected ? "bluetooth_connected" : (BluetoothService.enabled ? "bluetooth" : "bluetooth_disabled")
                    text: I18n.tr("Bluetooth")
                    description: BluetoothService.connected ? I18n.tr("Connected") : (BluetoothService.enabled ? I18n.tr("On") : I18n.tr("Off"))
                    checked: BluetoothService.enabled
                    onToggled: {
                        if (!BluetoothService.connecting)
                            BluetoothService.toggleBluetooth();
                    }
                }
            }

            CcGroup {
                visible: (DMSNetworkService.vpnAvailable && (DMSNetworkService.profiles?.length ?? 0) > 0) || TailscaleService.available

                CcToggleRow {
                    visible: DMSNetworkService.vpnAvailable && (DMSNetworkService.profiles?.length ?? 0) > 0
                    iconName: "vpn_key"
                    text: I18n.tr("VPN", "virtual private network, widget and page title")
                    description: {
                        if (DMSNetworkService.vpnIsBusy || DMSNetworkService.vpnConnecting)
                            return I18n.tr("Connecting...");
                        if (!DMSNetworkService.connected || DMSNetworkService.activeState !== "activated")
                            return I18n.tr("Disconnected");
                        const names = DMSNetworkService.activeNames || [];
                        return names.length <= 1 ? (names[0] || I18n.tr("Connected")) : names[0] + " +" + (names.length - 1);
                    }
                    checked: DMSNetworkService.connected && DMSNetworkService.activeState === "activated"
                    onToggled: DMSNetworkService.toggleVpn()
                }

                CcToggleRow {
                    visible: TailscaleService.available
                    iconName: "device_hub"
                    text: I18n.tr("Tailscale", "Tailscale mesh VPN widget title")
                    description: TailscaleService.connected ? (TailscaleService.tailnetName || I18n.tr("Connected")) : I18n.tr("Disconnected")
                    checked: TailscaleService.connected
                    onToggled: checked => {
                        if (checked)
                            TailscaleService.connectTailscale(null);
                        else
                            TailscaleService.disconnectTailscale(null);
                    }
                }
            }

            CcGroup {
                visible: BluetoothService.available && BluetoothService.enabled && btRepeater.count > 0

                Repeater {
                    id: btRepeater

                    model: connChrome.pairedDevices

                    CcListRow {
                        required property var modelData

                        readonly property bool isConnected: Boolean(modelData.connected)
                        readonly property string batText: modelData.batteryAvailable && modelData.battery > 0 ? Math.round(modelData.battery <= 1 ? modelData.battery * 100 : modelData.battery) + "%" : ""

                        iconName: BluetoothService.getDeviceIcon(modelData)
                        title: modelData.name || modelData.alias || modelData.address || ""
                        subtitle: [isConnected ? I18n.tr("Connected") : I18n.tr("Disconnected"), batText].filter(Boolean).join(" · ")
                        active: isConnected
                        clickable: true
                        onClicked: {
                            if (isConnected)
                                modelData.disconnect();
                            else
                                BluetoothService.connectDeviceWithTrust(modelData);
                        }
                    }
                }
            }
        }
    }

    Component {
        id: dndPocket

        IslandPocketChrome {
            iconName: SessionData.doNotDisturb ? "do_not_disturb_on" : "notifications_paused"
            badgeRole: SessionData.doNotDisturb ? "primary" : "neutral"
            title: I18n.tr("Do not disturb")
            diveLabel: I18n.tr("Control Center")
            onDiveRequested: root.controller.diveFromPocket()
            onCloseRequested: root.controller.requestCollapse()

            DoNotDisturbDetail {
                width: parent.width
                height: Math.min(256, Math.max(180, implicitHeight))
            }
        }
    }

    Component {
        id: idleInhibitorPocket

        IslandPocketChrome {
            iconName: "local_cafe"
            badgeRole: SessionService.idleInhibited ? "primary" : "neutral"
            title: I18n.tr("Keep Awake")
            diveLabel: I18n.tr("Control Center")
            onDiveRequested: root.controller.diveFromPocket()
            onCloseRequested: root.controller.requestCollapse()

            IdleInhibitorDetail {
                width: parent.width
                height: Math.min(284, Math.max(180, implicitHeight))
            }
        }
    }

    Component {
        id: weatherPocket

        IslandPocketChrome {
            Ref {
                service: WeatherService
                active: root.pocketOpen && root.pocketKind === "weather"
            }

            iconName: WeatherService.getWeatherIcon(WeatherService.weather.wCode)
            badgeRole: "primary"
            title: I18n.tr("Weather")
            subtitle: WeatherService.weather.city || ""
            diveLabel: I18n.tr("Open")
            onDiveRequested: root.controller.diveFromPocket()
            onCloseRequested: root.controller.requestCollapse()

            Row {
                width: parent.width
                spacing: Theme.spacingM

                Item {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Theme.buttonHeightM
                    height: width

                    DMaterialShape {
                        anchors.fill: parent
                        shape: "cookie9"
                        color: Theme.primaryContainer
                    }

                    DIcon {
                        anchors.centerIn: parent
                        name: WeatherService.getWeatherIcon(WeatherService.weather.wCode)
                        size: Theme.iconSizeLarge
                        color: Theme.onPrimaryContainer
                    }
                }

                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.max(0, parent.width - Theme.buttonHeightM - parent.spacing)
                    spacing: Theme.spacingXXS

                    StyledText {
                        width: parent.width
                        text: WeatherService.currentTempText() + " · " + WeatherService.getWeatherCondition(WeatherService.weather.wCode)
                        color: Theme.surfaceText
                        font.pixelSize: Theme.fontSizeLarge
                        font.weight: Theme.fontWeightMedium
                        elide: Text.ElideRight
                    }

                    StyledText {
                        width: parent.width
                        text: {
                            const parts = [];
                            if (WeatherService.weather.available) {
                                const feels = SettingsData.useFahrenheit ? WeatherService.weather.feelsLikeF : WeatherService.weather.feelsLike;
                                if (feels !== undefined)
                                    parts.push(I18n.tr("Feels Like %1°").arg(Math.round(feels)));
                                if (WeatherService.weather.humidity > 0)
                                    parts.push(I18n.tr("Humidity") + " " + WeatherService.formatPercent(WeatherService.weather.humidity));
                                if (WeatherService.weather.wind)
                                    parts.push(I18n.tr("Wind") + " " + WeatherService.formatSpeed(WeatherService.weather.wind));
                            }
                            return parts.join(" · ");
                        }
                        color: Theme.surfaceTextSecondary
                        font.pixelSize: Theme.fontSizeSmall
                        elide: Text.ElideRight
                    }
                }
            }

            WeatherForecastWidget {
                width: parent.width
                height: 156
                live: root.pocketOpen && root.pocketKind === "weather"
                chartMode: false
                daily: false
            }
        }
    }

    Component {
        id: notificationPocket

        IslandPocketChrome {
            readonly property var wrapper: root.notificationModel.displayWrapper

            iconName: "notifications"
            badgeRole: root.notificationModel.critical ? "error" : "primary"
            title: root.notificationModel.appName || I18n.tr("Notifications")
            subtitle: root.notificationModel.timeText
            diveLabel: I18n.tr("Open")
            onDiveRequested: root.controller.diveFromPocket()
            onCloseRequested: root.controller.requestCollapse()

            Loader {
                width: parent.width
                active: !!root.notificationModel.displayWrapper
                visible: active
                sourceComponent: Notifications.NotificationCard {
                    width: parent.width
                    surfaceColor: "transparent"
                    border.width: 0
                    animateHeight: false
                    notificationData: root.notificationModel.displayWrapper
                    showActions: true
                    showDismiss: true
                    onDismissRequested: root.notificationModel.dismiss()
                    onActionRequested: action => {
                        if (action?.invoke)
                            action.invoke();
                        root.notificationModel.dismiss();
                    }
                    onBodyClicked: root.controller.diveFromPocket()
                }
            }

            Column {
                width: parent.width
                visible: !root.notificationModel.displayWrapper
                spacing: Theme.spacingXS

                StyledText {
                    width: parent.width
                    text: root.notificationModel.summary
                    textFormat: Text.PlainText
                    color: Theme.surfaceText
                    font.pixelSize: Theme.fontSizeMedium
                    font.weight: Theme.fontWeightMedium
                    wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                    maximumLineCount: 2
                    elide: Text.ElideRight
                }

                StyledText {
                    width: parent.width
                    visible: text.length > 0
                    text: root.notificationModel.body
                    textFormat: Text.PlainText
                    color: Theme.surfaceTextSecondary
                    font.pixelSize: Theme.fontSizeSmall
                    wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                    maximumLineCount: 3
                    elide: Text.ElideRight
                }
            }
        }
    }

    Component {
        id: notificationsPocket

        IslandPocketChrome {
            id: notificationsChrome

            readonly property var recentItems: {
                const active = NotificationService.notifications || [];
                if (active.length > 0)
                    return active.slice(0, 3);
                return (NotificationService.historyList || []).slice(0, 3);
            }
            readonly property bool showingHistory: (NotificationService.notifications?.length ?? 0) === 0

            iconName: NotificationService.notifications.length > 0 ? "notifications_active" : "notifications"
            badgeRole: NotificationService.notifications.length > 0 ? "primary" : "neutral"
            title: I18n.tr("Notifications")
            diveLabel: I18n.tr("Open")
            onDiveRequested: root.controller.diveFromPocket()
            onCloseRequested: root.controller.requestCollapse()

            Row {
                width: parent.width
                spacing: Theme.spacingS

                DButton {
                    buttonHeight: Theme.buttonHeightXS
                    variant: SessionData.doNotDisturb ? "filled" : "tonal"
                    iconName: SessionData.doNotDisturb ? "do_not_disturb_on" : "notifications"
                    iconSize: Theme.iconSizeSmall
                    text: I18n.tr("Do not disturb")
                    onClicked: SessionData.setDoNotDisturb(!SessionData.doNotDisturb, 0)
                }

                DButton {
                    visible: NotificationService.notifications.length > 0
                    buttonHeight: Theme.buttonHeightXS
                    variant: "outlined"
                    iconName: "clear_all"
                    iconSize: Theme.iconSizeSmall
                    text: I18n.tr("Clear All")
                    onClicked: NotificationService.clearAllNotifications()
                }
            }

            Column {
                width: parent.width
                spacing: Theme.spacingXS
                visible: recentRepeater.count > 0

                Repeater {
                    id: recentRepeater

                    model: notificationsChrome.recentItems

                    Loader {
                        id: notifRow

                        required property var modelData

                        width: parent.width
                        sourceComponent: notificationsChrome.showingHistory ? historyRowComp : activeRowComp

                        Component {
                            id: historyRowComp

                            HistoryNotificationCard {
                                width: parent.width
                                historyItem: notifRow.modelData
                                nested: true
                            }
                        }

                        Component {
                            id: activeRowComp

                            Notifications.NotificationCard {
                                width: parent.width
                                notificationData: notifRow.modelData
                                animateHeight: false
                                showActions: false
                                onDismissRequested: NotificationService.dismissNotification(notifRow.modelData)
                                onBodyClicked: root.controller.diveFromPocket()
                            }
                        }
                    }
                }
            }
        }
    }

    Component {
        id: builtinLivePocket

        Item {
            id: builtinRoot

            implicitHeight: builtinChrome.implicitHeight

            function focusFace() {
                return builtinChrome.focusFace();
            }

            Component.onDestruction: {
                if (ssDragHost.dragPassthrough)
                    root.controller.setDragPassthrough("pocketScreenshot", false);
            }

            function startScreenshotDrag() {
                const fileUri = builtinChrome.screenshotMeta?.fileUri ?? "";
                if (!fileUri || ssDragLauncher.dragging)
                    return;
                ssDragGhost.imageSource = fileUri;
                ssDragLauncher.launch(ssDragHost, ssDragGhost, {
                    "text/uri-list": fileUri + "\r\n",
                    "x-special/gnome-copied-files": "copy\n" + fileUri + "\n"
                }, Qt.point(ssDragGhost.width / 2, ssDragGhost.height / 2), () => {
                    ssDragGhost.imageSource = "";
                    return false;
                });
            }

            QtObject {
                id: ssDragHost

                property bool dragPassthrough: false
                onDragPassthroughChanged: root.controller.setDragPassthrough("pocketScreenshot", dragPassthrough)
            }

            DDragLauncher {
                id: ssDragLauncher

                width: 1
                height: 1
                visible: true
                opacity: 0
                supportedActions: Qt.CopyAction
            }

            Rectangle {
                id: ssDragGhost

                property string imageSource: ""

                x: -9999
                y: -9999
                visible: true
                width: Theme.buttonHeightM + Theme.spacingL
                height: Theme.buttonHeightM + Theme.spacingL
                radius: Theme.cornerRadiusM
                color: Theme.chipSurface
                border.width: Theme.outlineWidth
                border.color: Theme.primary
                clip: true

                Image {
                    anchors.fill: parent
                    anchors.margins: Theme.spacingXS
                    visible: ssDragGhost.imageSource !== ""
                    source: ssDragGhost.imageSource
                    sourceSize.width: ssDragGhost.width
                    sourceSize.height: ssDragGhost.height
                    cache: false
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: false
                    smooth: true
                }
            }

            IslandPocketChrome {
                id: builtinChrome

                anchors.fill: parent

                readonly property var entry: root.activeEntry
                readonly property string source: entry?.source ?? ""
                readonly property bool isTimer: source === "timer"
                readonly property bool isRecording: source === "recording"
                readonly property bool isDrive: source === "drive"
                readonly property bool isScreenshot: source === "screenshot"
                readonly property string currentScreenshotKey: isScreenshot ? ((entry?.id ?? "") + ":" + (entry?.revision ?? 0)) : ""
                readonly property var liveScreenshotMeta: isScreenshot ? IslandBuiltinService.screenshotInfo(entry?.id ?? "") : null
                property string _latchedScreenshotKey: ""
                property var _latchedScreenshotMeta: null
                property var screenshotMeta: null

                function syncScreenshotMeta() {
                    if (!isScreenshot) {
                        _latchedScreenshotKey = "";
                        _latchedScreenshotMeta = null;
                        screenshotMeta = null;
                        return;
                    }
                    if (liveScreenshotMeta) {
                        _latchedScreenshotKey = currentScreenshotKey;
                        _latchedScreenshotMeta = liveScreenshotMeta;
                        screenshotMeta = liveScreenshotMeta;
                        return;
                    }
                    if (_latchedScreenshotKey !== currentScreenshotKey) {
                        _latchedScreenshotKey = currentScreenshotKey;
                        _latchedScreenshotMeta = null;
                    }
                    screenshotMeta = _latchedScreenshotMeta;
                }

                onIsScreenshotChanged: syncScreenshotMeta()
                onCurrentScreenshotKeyChanged: syncScreenshotMeta()
                onLiveScreenshotMetaChanged: syncScreenshotMeta()
                Component.onCompleted: syncScreenshotMeta()
                readonly property bool hasScreenshotFile: Boolean(screenshotMeta?.filePath)
                readonly property bool timerDone: isTimer && (entry?.progress === 0 && !entry?.persistent)

                iconName: isScreenshot ? "crop_free" : (entry?.icon || (isRecording ? "screen_record" : isDrive ? "usb" : "timer"))
                badgeRole: isRecording ? "error" : "primary"
                title: isScreenshot ? (hasScreenshotFile ? (screenshotMeta.fileName || entry?.title || I18n.tr("Screenshot", "noun, settings page name for screenshot defaults")) : I18n.tr("Screenshot copied")) : (isTimer ? (entry?.subtitle || I18n.tr("Duration")) : (isRecording ? I18n.tr("Screen sharing") : (entry?.title || "")))
                subtitle: isScreenshot ? (entry?.subtitle || "") : (isDrive ? (entry?.status || I18n.tr("Connected")) : (isRecording ? (entry?.status || I18n.tr("Active")) : ""))
                onCloseRequested: root.controller.requestCollapse()

                Rectangle {
                    id: ssPreviewCard

                    visible: builtinChrome.isScreenshot && Boolean(builtinChrome.screenshotMeta?.previewUri)
                    width: parent.width
                    height: 152
                    radius: Theme.cornerRadiusM
                    color: Theme.chipSurface
                    border.width: Theme.dividerWidth
                    border.color: Theme.outlineVariant
                    clip: true

                    Image {
                        anchors.fill: parent
                        source: root.pocketOpen && builtinChrome.isScreenshot ? (builtinChrome.screenshotMeta?.previewUri ?? "") : ""
                        cache: false
                        asynchronous: true
                        fillMode: Image.PreserveAspectFit
                        mipmap: true
                        sourceSize: Qt.size(Math.ceil(width * 2), Math.ceil(height * 2))
                    }

                    MouseArea {
                        id: ssPreviewMouse

                        property point pressPos: Qt.point(0, 0)
                        property bool dragTriggered: false

                        anchors.fill: parent
                        enabled: builtinChrome.hasScreenshotFile
                        acceptedButtons: Qt.LeftButton
                        cursorShape: Qt.OpenHandCursor
                        onPressed: mouse => {
                            ssPreviewMouse.pressPos = Qt.point(mouse.x, mouse.y);
                            ssPreviewMouse.dragTriggered = false;
                        }
                        onPositionChanged: mouse => {
                            if (!pressed || ssPreviewMouse.dragTriggered || !(mouse.buttons & Qt.LeftButton))
                                return;
                            const dx = mouse.x - ssPreviewMouse.pressPos.x;
                            const dy = mouse.y - ssPreviewMouse.pressPos.y;
                            if (dx * dx + dy * dy > 36) {
                                ssPreviewMouse.dragTriggered = true;
                                builtinRoot.startScreenshotDrag();
                            }
                        }
                        onClicked: {
                            if (ssPreviewMouse.dragTriggered)
                                return;
                            IslandBuiltinService.invokeScreenshotAction(builtinChrome.entry.id, "open");
                            root.controller.requestCollapse();
                        }
                    }
                }

                Row {
                    width: parent.width
                    spacing: Theme.spacingM
                    visible: builtinChrome.isTimer || builtinChrome.isRecording

                    DRingGauge {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: builtinChrome.isTimer
                        width: Theme.buttonHeightM
                        height: width
                        value: builtinChrome.isTimer ? Math.max(0, Math.min(1, builtinChrome.entry?.progress ?? 0)) : -1
                        strokeWidth: 4
                        ringColor: Theme.primary
                        trackColor: Theme.withAlpha(Theme.primary, 0.22)
                    }

                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: builtinChrome.entry?.title ?? ""
                        textFormat: Text.PlainText
                        color: builtinChrome.isRecording ? Theme.error : Theme.surfaceText
                        font.pixelSize: Theme.fontSizeXXLarge
                        font.weight: Theme.fontWeightMedium
                        font.features: ({ "tnum": 1 })
                    }
                }

                Flow {
                    width: parent.width
                    spacing: Theme.spacingS

                    DButton {
                        visible: builtinChrome.isTimer && !builtinChrome.timerDone
                        buttonHeight: Theme.buttonHeightXS
                        variant: "filled"
                        text: "+1m"
                        onClicked: IslandActivityService.invoke("timer", builtinChrome.entry.id, "add60")
                    }

                    DButton {
                        visible: builtinChrome.isTimer && !builtinChrome.timerDone
                        buttonHeight: Theme.buttonHeightXS
                        variant: "tonal"
                        text: "+5m"
                        onClicked: IslandBuiltinService.addTimerSeconds(300, builtinChrome.entry.id)
                    }

                    DButton {
                        visible: builtinChrome.isTimer && !builtinChrome.timerDone
                        buttonHeight: Theme.buttonHeightXS
                        variant: "outlined"
                        danger: true
                        text: I18n.tr("Stop")
                        onClicked: {
                            IslandActivityService.invoke("timer", builtinChrome.entry.id, "cancel");
                            root.controller.requestCollapse();
                        }
                    }

                    DButton {
                        visible: builtinChrome.isTimer && builtinChrome.timerDone
                        buttonHeight: Theme.buttonHeightXS
                        variant: "tonal"
                        text: I18n.tr("Dismiss")
                        onClicked: {
                            IslandActivityService.invoke("timer", builtinChrome.entry.id, "dismiss");
                            root.controller.requestCollapse();
                        }
                    }

                    DButton {
                        visible: builtinChrome.isRecording
                        buttonHeight: Theme.buttonHeightXS
                        variant: "filled"
                        danger: true
                        iconName: "visibility_off"
                        iconSize: Theme.iconSizeSmall
                        text: I18n.tr("Hide")
                        onClicked: {
                            IslandActivityService.invoke("recording", builtinChrome.entry.id, "stop");
                            root.controller.requestCollapse();
                        }
                    }

                    DButton {
                        visible: builtinChrome.isDrive
                        buttonHeight: Theme.buttonHeightXS
                        variant: "filled"
                        iconName: "folder_open"
                        iconSize: Theme.iconSizeSmall
                        text: I18n.tr("Open")
                        onClicked: IslandActivityService.invoke("drive", builtinChrome.entry.id, "open")
                    }

                    DButton {
                        visible: builtinChrome.isDrive
                        buttonHeight: Theme.buttonHeightXS
                        variant: "outlined"
                        danger: true
                        iconName: "eject"
                        iconSize: Theme.iconSizeSmall
                        text: I18n.tr("Disconnect")
                        onClicked: {
                            IslandActivityService.invoke("drive", builtinChrome.entry.id, "unmount");
                            root.controller.requestCollapse();
                        }
                    }

                    DButton {
                        visible: builtinChrome.isDrive && !!builtinChrome.entry?.dismissible
                        buttonHeight: Theme.buttonHeightXS
                        variant: "text"
                        text: I18n.tr("Dismiss")
                        onClicked: {
                            IslandActivityService.remove(builtinChrome.entry.source, builtinChrome.entry.id);
                            root.controller.requestCollapse();
                        }
                    }

                    DButton {
                        visible: builtinChrome.isScreenshot && builtinChrome.hasScreenshotFile
                        buttonHeight: Theme.buttonHeightXS
                        variant: "filled"
                        iconName: "draw"
                        iconSize: Theme.iconSizeSmall
                        text: I18n.tr("Annotate")
                        onClicked: {
                            IslandBuiltinService.invokeScreenshotAction(builtinChrome.entry.id, "annotate");
                            root.controller.requestCollapse();
                        }
                    }

                    DButton {
                        visible: builtinChrome.isScreenshot && builtinChrome.hasScreenshotFile
                        buttonHeight: Theme.buttonHeightXS
                        variant: "tonal"
                        iconName: "inventory_2"
                        iconSize: Theme.iconSizeSmall
                        text: I18n.tr("Hold on Shelf")
                        onClicked: {
                            IslandBuiltinService.invokeScreenshotAction(builtinChrome.entry.id, "shelf");
                            root.controller.requestCollapse();
                        }
                    }

                    DButton {
                        visible: builtinChrome.isScreenshot && builtinChrome.hasScreenshotFile
                        buttonHeight: Theme.buttonHeightXS
                        variant: "tonal"
                        iconName: "open_in_new"
                        iconSize: Theme.iconSizeSmall
                        text: I18n.tr("Open")
                        onClicked: {
                            IslandBuiltinService.invokeScreenshotAction(builtinChrome.entry.id, "open");
                            root.controller.requestCollapse();
                        }
                    }

                    DButton {
                        visible: builtinChrome.isScreenshot && builtinChrome.hasScreenshotFile
                        buttonHeight: Theme.buttonHeightXS
                        variant: "outlined"
                        danger: true
                        iconName: "delete"
                        iconSize: Theme.iconSizeSmall
                        text: I18n.tr("Delete", "verb, delete button and confirm action")
                        onClicked: {
                            IslandBuiltinService.invokeScreenshotAction(builtinChrome.entry.id, "delete");
                            root.controller.requestCollapse();
                        }
                    }

                    DButton {
                        visible: builtinChrome.isScreenshot && !builtinChrome.hasScreenshotFile
                        buttonHeight: Theme.buttonHeightXS
                        variant: "tonal"
                        text: I18n.tr("Dismiss", "island notification face: dismiss button")
                        onClicked: {
                            IslandBuiltinService.invokeScreenshotAction(builtinChrome.entry.id, "dismiss");
                            root.controller.requestCollapse();
                        }
                    }
                }
            }
        }
    }

    Component {
        id: pluginLivePocket

        DFlickable {
            id: pluginFlick

            implicitHeight: pluginFace.expandedHeight
            clip: true
            contentWidth: width
            contentHeight: pluginFace.expandedHeight
            interactive: contentHeight > height + 1
            fadeEdges: contentHeight > height + 1

            function focusFace() {
                return pluginFace.focusFace();
            }

            LiveActivityFace {
                id: pluginFace

                width: pluginFlick.width
                height: Math.max(pluginFlick.height, pluginFace.expandedHeight)
                controller: root.controller
                activity: root.activeEntry
                foreground: Theme.surfaceText
                expanded: true
            }
        }
    }
}
