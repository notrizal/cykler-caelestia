pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.utils

Singleton {
    id: root

    readonly property string configPath: `${Paths.config}/custom.json`
    property bool loaded: false
    property bool syncing: false
    property var rawData: ({})

    property bool liveWallpaperPauseBehindWindows: true
    property bool liveWallpaperPauseOnBattery: false
    property bool liveWallpaperPauseWithMultipleWindows: true
    property real liveWallpaperAreaThreshold: 0.7

    property bool notchMusicPlayersOnly: true

    property bool dashboardShowOnScroll: false
    property bool sidebarShowOnScroll: false
    property bool utilitiesShowOnHover: true
    property bool utilitiesShowOnScroll: false

    property bool floatingWindowMode: false

    property bool dockEnabled: true
    property string dockVisibility: "DodgeWindows"
    property string dockHoverEffect: "Magnification"
    property string dockActiveClickAction: "DoNothing"
    property int dockIconSize: 36
    property int dockPreviewDelay: 160
    property int dockHideDelay: 350
    property bool dockPerMonitorWindows: true
    property var dockPinnedApps: []
    property var dockExcludedScreens: []

    function loadFromText(text: string): void {
        let data = {};
        try {
            const parsed = JSON.parse(text);
            if (parsed && typeof parsed === "object" && !Array.isArray(parsed))
                data = parsed;
        } catch (e) {
            data = {};
        }

        root.syncing = true;
        root.rawData = data;

        const lw = (data.liveWallpaper && typeof data.liveWallpaper === "object" && !Array.isArray(data.liveWallpaper)) ? data.liveWallpaper : {};
        root.liveWallpaperPauseBehindWindows = typeof lw.pauseBehindWindows === "boolean" ? lw.pauseBehindWindows : true;
        root.liveWallpaperPauseOnBattery = typeof lw.pauseOnBattery === "boolean" ? lw.pauseOnBattery : false;
        root.liveWallpaperPauseWithMultipleWindows = typeof lw.pauseWithMultipleWindows === "boolean" ? lw.pauseWithMultipleWindows : true;
        if (typeof lw.areaThreshold === "number" && isFinite(lw.areaThreshold))
            root.liveWallpaperAreaThreshold = Math.max(0.3, Math.min(1.0, Math.round(lw.areaThreshold * 100) / 100));
        else
            root.liveWallpaperAreaThreshold = 0.7;

        const nt = (data.notch && typeof data.notch === "object" && !Array.isArray(data.notch)) ? data.notch : {};
        root.notchMusicPlayersOnly = typeof nt.musicPlayersOnly === "boolean" ? nt.musicPlayersOnly : true;

        const dr = (data.drawers && typeof data.drawers === "object" && !Array.isArray(data.drawers)) ? data.drawers : {};
        root.dashboardShowOnScroll = typeof dr.dashboardShowOnScroll === "boolean" ? dr.dashboardShowOnScroll : false;
        root.sidebarShowOnScroll = typeof dr.sidebarShowOnScroll === "boolean" ? dr.sidebarShowOnScroll : false;
        root.utilitiesShowOnHover = typeof dr.utilitiesShowOnHover === "boolean" ? dr.utilitiesShowOnHover : true;
        root.utilitiesShowOnScroll = typeof dr.utilitiesShowOnScroll === "boolean" ? dr.utilitiesShowOnScroll : false;

        const wm = (data.windowMode && typeof data.windowMode === "object" && !Array.isArray(data.windowMode)) ? data.windowMode : {};
        root.floatingWindowMode = typeof wm.floatingWindowMode === "boolean" ? wm.floatingWindowMode : false;

        const dk = (data.dock && typeof data.dock === "object" && !Array.isArray(data.dock)) ? data.dock : {};
        root.dockEnabled = typeof dk.enabled === "boolean" ? dk.enabled : true;
        root.dockVisibility = ["AlwaysShow", "Floating", "AutoHide", "DodgeWindows"].includes(dk.visibility) ? dk.visibility : "DodgeWindows";
        root.dockHoverEffect = ["Magnification", "Highlight"].includes(dk.hoverEffect) ? dk.hoverEffect : "Magnification";
        root.dockActiveClickAction = ["Minimize", "DoNothing"].includes(dk.activeClickAction) ? dk.activeClickAction : "DoNothing";
        root.dockIconSize = (typeof dk.iconSize === "number" && isFinite(dk.iconSize)) ? Math.max(24, Math.min(72, Math.round(dk.iconSize))) : 36;
        root.dockPreviewDelay = (typeof dk.previewDelay === "number" && isFinite(dk.previewDelay)) ? Math.max(40, Math.min(1000, Math.round(dk.previewDelay))) : 160;
        root.dockHideDelay = (typeof dk.hideDelay === "number" && isFinite(dk.hideDelay)) ? Math.max(80, Math.min(2000, Math.round(dk.hideDelay))) : 350;
        root.dockPerMonitorWindows = typeof dk.perMonitorWindows === "boolean" ? dk.perMonitorWindows : true;
        root.dockPinnedApps = Array.isArray(dk.pinnedApps) ? dk.pinnedApps.filter(v => typeof v === "string") : [];
        root.dockExcludedScreens = Array.isArray(dk.excludedScreens) ? dk.excludedScreens.filter(v => typeof v === "string") : [];

        root.syncing = false;
        root.loaded = true;
    }

    function scheduleSave(): void {
        if (!root.syncing)
            saveTimer.restart();
    }

    function writeConfig(): void {
        const out = Object.assign({}, root.rawData);
        const existingLw = (out.liveWallpaper && typeof out.liveWallpaper === "object" && !Array.isArray(out.liveWallpaper)) ? out.liveWallpaper : {};
        out.liveWallpaper = Object.assign({}, existingLw, {
            pauseBehindWindows: root.liveWallpaperPauseBehindWindows,
            pauseOnBattery: root.liveWallpaperPauseOnBattery,
            pauseWithMultipleWindows: root.liveWallpaperPauseWithMultipleWindows,
            areaThreshold: root.liveWallpaperAreaThreshold
        });
        const existingNotch = (out.notch && typeof out.notch === "object" && !Array.isArray(out.notch)) ? out.notch : {};
        out.notch = Object.assign({}, existingNotch, {
            musicPlayersOnly: root.notchMusicPlayersOnly
        });
        const existingDrawers = (out.drawers && typeof out.drawers === "object" && !Array.isArray(out.drawers)) ? out.drawers : {};
        out.drawers = Object.assign({}, existingDrawers, {
            dashboardShowOnScroll: root.dashboardShowOnScroll,
            sidebarShowOnScroll: root.sidebarShowOnScroll,
            utilitiesShowOnHover: root.utilitiesShowOnHover,
            utilitiesShowOnScroll: root.utilitiesShowOnScroll
        });
        const existingWm = (out.windowMode && typeof out.windowMode === "object" && !Array.isArray(out.windowMode)) ? out.windowMode : {};
        out.windowMode = Object.assign({}, existingWm, {
            floatingWindowMode: root.floatingWindowMode
        });
        const existingDock = (out.dock && typeof out.dock === "object" && !Array.isArray(out.dock)) ? out.dock : {};
        out.dock = Object.assign({}, existingDock, {
            enabled: root.dockEnabled,
            visibility: root.dockVisibility,
            hoverEffect: root.dockHoverEffect,
            activeClickAction: root.dockActiveClickAction,
            iconSize: root.dockIconSize,
            previewDelay: root.dockPreviewDelay,
            hideDelay: root.dockHideDelay,
            perMonitorWindows: root.dockPerMonitorWindows,
            pinnedApps: [...root.dockPinnedApps],
            excludedScreens: [...root.dockExcludedScreens]
        });
        root.rawData = out;
        configFile.setText(`${JSON.stringify(out, null, 4)}\n`);
    }

    function setLiveWallpaperPauseBehindWindows(v: bool): void {
        if (root.liveWallpaperPauseBehindWindows === v)
            return;
        root.liveWallpaperPauseBehindWindows = v;
        root.scheduleSave();
    }

    function setLiveWallpaperPauseOnBattery(v: bool): void {
        if (root.liveWallpaperPauseOnBattery === v)
            return;
        root.liveWallpaperPauseOnBattery = v;
        root.scheduleSave();
    }

    function setLiveWallpaperPauseWithMultipleWindows(v: bool): void {
        if (root.liveWallpaperPauseWithMultipleWindows === v)
            return;
        root.liveWallpaperPauseWithMultipleWindows = v;
        root.scheduleSave();
    }

    function setLiveWallpaperAreaThreshold(v: real): void {
        const clamped = Math.max(0.3, Math.min(1.0, Math.round(v * 100) / 100));
        if (root.liveWallpaperAreaThreshold === clamped)
            return;
        root.liveWallpaperAreaThreshold = clamped;
        root.scheduleSave();
    }

    function setNotchMusicPlayersOnly(v: bool): void {
        if (root.notchMusicPlayersOnly === v)
            return;
        root.notchMusicPlayersOnly = v;
        root.scheduleSave();
    }

    function setDashboardShowOnScroll(v: bool): void {
        if (root.dashboardShowOnScroll === v)
            return;
        root.dashboardShowOnScroll = v;
        root.scheduleSave();
    }

    function setSidebarShowOnScroll(v: bool): void {
        if (root.sidebarShowOnScroll === v)
            return;
        root.sidebarShowOnScroll = v;
        root.scheduleSave();
    }

    function setUtilitiesShowOnHover(v: bool): void {
        if (root.utilitiesShowOnHover === v)
            return;
        root.utilitiesShowOnHover = v;
        root.scheduleSave();
    }

    function setUtilitiesShowOnScroll(v: bool): void {
        if (root.utilitiesShowOnScroll === v)
            return;
        root.utilitiesShowOnScroll = v;
        root.scheduleSave();
    }

    function setFloatingWindowMode(v: bool): void {
        if (root.floatingWindowMode === v)
            return;
        root.floatingWindowMode = v;
        root.scheduleSave();
    }

    function setDockEnabled(v: bool): void {
        if (root.dockEnabled === v)
            return;
        root.dockEnabled = v;
        root.scheduleSave();
    }

    function setDockVisibility(v: string): void {
        if (!["AlwaysShow", "Floating", "AutoHide", "DodgeWindows"].includes(v) || root.dockVisibility === v)
            return;
        root.dockVisibility = v;
        root.scheduleSave();
    }

    function setDockHoverEffect(v: string): void {
        if (!["Magnification", "Highlight"].includes(v) || root.dockHoverEffect === v)
            return;
        root.dockHoverEffect = v;
        root.scheduleSave();
    }

    function setDockActiveClickAction(v: string): void {
        if (!["Minimize", "DoNothing"].includes(v) || root.dockActiveClickAction === v)
            return;
        root.dockActiveClickAction = v;
        root.scheduleSave();
    }

    function setDockIconSize(v: int): void {
        const clamped = Math.max(24, Math.min(72, Math.round(v)));
        if (root.dockIconSize === clamped)
            return;
        root.dockIconSize = clamped;
        root.scheduleSave();
    }

    function setDockPreviewDelay(v: int): void {
        const clamped = Math.max(40, Math.min(1000, Math.round(v)));
        if (root.dockPreviewDelay === clamped)
            return;
        root.dockPreviewDelay = clamped;
        root.scheduleSave();
    }

    function setDockHideDelay(v: int): void {
        const clamped = Math.max(80, Math.min(2000, Math.round(v)));
        if (root.dockHideDelay === clamped)
            return;
        root.dockHideDelay = clamped;
        root.scheduleSave();
    }

    function setDockPerMonitorWindows(v: bool): void {
        if (root.dockPerMonitorWindows === v)
            return;
        root.dockPerMonitorWindows = v;
        root.scheduleSave();
    }

    function setDockPinnedApps(v: var): void {
        const next = Array.isArray(v) ? v.filter(item => typeof item === "string") : [];
        root.dockPinnedApps = next;
        root.scheduleSave();
    }

    function setDockExcludedScreens(v: var): void {
        const next = Array.isArray(v) ? v.filter(item => typeof item === "string") : [];
        root.dockExcludedScreens = next;
        root.scheduleSave();
    }

    FileView {
        id: configFile

        path: root.configPath
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.loadFromText(text())
        onLoadFailed: root.loaded = true
    }

    Timer {
        id: saveTimer

        interval: 300
        onTriggered: root.writeConfig()
    }
}
