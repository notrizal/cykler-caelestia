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
