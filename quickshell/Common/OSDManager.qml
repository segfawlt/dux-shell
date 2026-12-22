pragma Singleton
pragma ComponentBehavior: Bound

import Quickshell
import QtQuick

Singleton {
    id: osdManager

    property var currentOSDsByScreen: ({})

    Timer {
        id: screensChangedDelayTimer
        interval: Timing.holdMedium
        repeat: false
        onTriggered: {
            const activeNames = {};
            for (let i = 0; i < Quickshell.screens.length; i++) {
                const name = Quickshell.screens[i]?.name;
                if (name && name !== "__proto__")
                    activeNames[name] = true;
            }
            const next = {};
            let changed = false;
            for (const screenName in osdManager.currentOSDsByScreen) {
                if (!Object.prototype.hasOwnProperty.call(osdManager.currentOSDsByScreen, screenName) || screenName === "__proto__")
                    continue;
                const osd = osdManager.currentOSDsByScreen[screenName];
                if (Object.prototype.hasOwnProperty.call(activeNames, screenName) && osd)
                    next[screenName] = osd;
                else
                    changed = true;
            }
            if (changed)
                osdManager.currentOSDsByScreen = next;
        }
    }
    Connections {
        target: Quickshell
        function onScreensChanged() {
            screensChangedDelayTimer.restart();
        }
    }

    function showOSD(osd) {
        if (!osd || !osd.screen || !osd.screen.name || osd.screen.name === "__proto__")
            return;
        const screenName = osd.screen.name;
        const currentOSD = Object.prototype.hasOwnProperty.call(currentOSDsByScreen, screenName) ? currentOSDsByScreen[screenName] : null;
        if (currentOSD === osd)
            return;

        // Publish the replacement before hiding the old instance so re-entrant hideOSD keeps the new entry.
        currentOSDsByScreen = Object.assign({}, currentOSDsByScreen, {
            [screenName]: osd
        });

        if (currentOSD && typeof currentOSD.hide === "function") {
            try {
                currentOSD.hide();
            } catch (e) {}
        }
    }

    function hideOSD(osd) {
        if (!osd)
            return;
        const next = {};
        let removed = false;
        for (const screenName in currentOSDsByScreen) {
            if (!Object.prototype.hasOwnProperty.call(currentOSDsByScreen, screenName) || screenName === "__proto__")
                continue;
            if (currentOSDsByScreen[screenName] === osd)
                removed = true;
            else
                next[screenName] = currentOSDsByScreen[screenName];
        }
        if (removed)
            currentOSDsByScreen = next;
    }
}
