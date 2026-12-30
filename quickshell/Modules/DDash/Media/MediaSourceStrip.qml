pragma ComponentBehavior: Bound

import QtQuick
import qs.Common

Item {
    id: root

    required property var player
    property bool showListeningPrefix: true

    readonly property string configuredStyle: root.player.sourceStyle ?? MediaOptions.defaultSourceStyle
    readonly property string resolvedStyle: {
        if (configuredStyle === "compact" || configuredStyle === "pills")
            return configuredStyle;
        return root.player.playerStyle === "material" ? "pills" : "compact";
    }
    readonly property Item primaryButton: stripLoader.item?.primaryButton ?? null
    readonly property var panelButtons: stripLoader.item?.panelButtons ?? []
    readonly property var focusTargets: stripLoader.item?.focusTargets ?? []

    implicitHeight: stripLoader.item?.implicitHeight ?? Theme.buttonHeightXS

    Loader {
        id: stripLoader

        anchors.fill: parent
        sourceComponent: root.resolvedStyle === "pills" ? railComponent : groupedComponent
    }

    Component {
        id: groupedComponent

        MediaSourceGrouped {
            player: root.player
            showListeningPrefix: root.showListeningPrefix
        }
    }

    Component {
        id: railComponent

        MediaSourceRail {
            player: root.player
            showListeningPrefix: root.showListeningPrefix
        }
    }
}
