pragma Singleton

import QtQuick
import Quickshell
import Caelestia.Config

Singleton {
    id: root

    // ShellScreen.name has no change signal in Quickshell; re-poll briefly while
    // newly attached wl_output screens still report an empty name before xdg_output.done.
    property int rev: 0
    property int pendingTicks: 0
    property string lastNames: ""

    readonly property list<ShellScreen> screens: {
        void root.rev;
        return Quickshell.screens.filter(s => s && s.name !== "" && GlobalConfig.forScreen(s.name).enabled);
    }

    function knownNamesKey(): string {
        return Quickshell.screens.filter(s => s && s.name !== "").map(s => s.name).join("\n");
    }

    function checkPending(): void {
        const key = root.knownNamesKey();
        if (key !== root.lastNames)
            root.lastNames = key;

        if (Quickshell.screens.some(s => s && s.name === "")) {
            root.pendingTicks = 0;
            namePollTimer.restart();
        } else {
            namePollTimer.stop();
        }
    }

    function isExcluded(screen: ShellScreen): bool {
        return !screen || screen.name === "" || !GlobalConfig.forScreen(screen.name).enabled;
    }

    Component.onCompleted: root.checkPending()

    Timer {
        id: namePollTimer

        interval: 50
        repeat: true
        onTriggered: {
            root.pendingTicks++;
            const key = root.knownNamesKey();
            if (key !== root.lastNames) {
                root.lastNames = key;
                root.rev++;
            }
            if (!Quickshell.screens.some(s => s && s.name === "") || root.pendingTicks >= 40)
                stop();
        }
    }

    Connections {
        function onScreensChanged(): void {
            root.checkPending();
        }

        target: Quickshell
    }
}
