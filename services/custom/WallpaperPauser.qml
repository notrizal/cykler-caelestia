pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Caelestia.State
import qs.services
import qs.services.custom

// Automatically pauses animated video wallpapers on battery or when covered by windows,
// combined with the manual play/pause toggle in Utilities (PersistentState.wallpaperPlaying).
Singleton {
    id: root

    property int revision: 0
    property var screenReasons: ({})

    function computeReasonForScreen(screen: ShellScreen): string {
        if (!PersistentState.wallpaperPlaying)
            return "Manual";
        if (CustomConfig.liveWallpaperPauseOnBattery && PowerSaving.onBattery)
            return "Battery";
        if (!screen || !CustomConfig.liveWallpaperPauseBehindWindows)
            return "";

        const monitor = Hypr.monitorFor(screen);
        if (!monitor)
            return "";

        const specialWs = Hypr.specialWorkspaceFor(monitor);
        const ws = (specialWs && specialWs.toplevels.values.length > 0) ? specialWs : monitor.activeWorkspace;
        if (!ws)
            return "";

        const toplevels = ws.toplevels.values;
        if (toplevels.length === 0)
            return "";

        if (toplevels.some(t => (t.lastIpcObject?.fullscreen ?? 0) > 0))
            return "Fullscreen";

        if (CustomConfig.liveWallpaperPauseWithMultipleWindows && toplevels.length >= 2)
            return "Multiple windows";

        const screenArea = screen.width * screen.height;
        if (screenArea > 0) {
            const threshold = screenArea * CustomConfig.liveWallpaperAreaThreshold;
            for (const t of toplevels) {
                const size = t.lastIpcObject?.size;
                if (size && size.length >= 2 && size[0] * size[1] >= threshold)
                    return "Window coverage";
            }
        }

        return "";
    }

    function recalculate(): void {
        const next = {};
        const prev = root.screenReasons;
        let changed = false;

        const screens = Quickshell.screens;
        if (Object.keys(prev).length !== screens.length)
            changed = true;

        for (const s of screens) {
            const reason = root.computeReasonForScreen(s);
            next[s.name] = reason;
            if (prev[s.name] !== reason)
                changed = true;
        }

        if (changed) {
            root.screenReasons = next;
            root.revision++;
        }
    }

    function isPausedFor(screen: ShellScreen): bool {
        void root.revision;
        if (!PersistentState.wallpaperPlaying)
            return true;
        if (!screen)
            return CustomConfig.liveWallpaperPauseOnBattery && PowerSaving.onBattery;
        return (root.screenReasons[screen.name] ?? "") !== "";
    }

    function reasonFor(screen: ShellScreen): string {
        void root.revision;
        if (!PersistentState.wallpaperPlaying)
            return "Manual";
        if (!screen)
            return (CustomConfig.liveWallpaperPauseOnBattery && PowerSaving.onBattery) ? "Battery" : "";
        return root.screenReasons[screen.name] ?? "";
    }

    Component.onCompleted: recalculate()

    Connections {
        function onLiveWallpaperPauseBehindWindowsChanged(): void {
            root.recalculate();
        }

        function onLiveWallpaperPauseOnBatteryChanged(): void {
            root.recalculate();
        }

        function onLiveWallpaperPauseWithMultipleWindowsChanged(): void {
            root.recalculate();
        }

        function onLiveWallpaperAreaThresholdChanged(): void {
            root.recalculate();
        }

        target: CustomConfig
    }

    Connections {
        function onWallpaperPlayingChanged(): void {
            root.recalculate();
        }

        target: PersistentState
    }

    Connections {
        function onOnBatteryChanged(): void {
            recalcTimer.restart();
        }

        target: PowerSaving
    }

    Connections {
        function onFocusedWorkspaceChanged(): void {
            recalcTimer.restart();
        }

        function onFocusedMonitorChanged(): void {
            recalcTimer.restart();
        }

        function onRawEvent(event: var): void {
            const n = event.name;
            if (n.startsWith("workspace") || n.startsWith("activewindow") || n.startsWith("createworkspace") || n.startsWith("destroyworkspace") || n.startsWith("activespecial") || ["fullscreen", "changefloatingmode", "minimize", "movewindow", "openwindow", "closewindow", "moveworkspace", "focusedmon", "windowtitle"].includes(n))
                recalcTimer.restart();
        }

        target: Hyprland
    }

    Timer {
        id: recalcTimer

        interval: 50
        onTriggered: root.recalculate()
    }

    // Re-evaluate shortly after startup once Hyprland and Quickshell screens settle
    Timer {
        id: startupTimer

        property int attempts: 0

        interval: 1000
        repeat: true
        running: true
        onTriggered: {
            root.recalculate();
            attempts++;
            if (attempts >= 5)
                running = false;
        }
    }
}
