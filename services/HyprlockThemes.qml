pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.Config
import qs.utils

Singleton {
    id: root

    property bool hyprlockChecked: false
    property bool hyprlockAvailable: false
    property bool listing: false
    property bool generating: false
    property bool ready: false
    property var themes: []

    property string activeThemeId: GlobalConfig.lock.hyprlockTheme || "caelestia"
    property string activeThemeName: "Caelestia Material"
    property string activeThemeDir: Quickshell.shellPath("assets/hyprlock-themes/caelestia")
    property string lastError: ""
    property var lastWarnings: []

    readonly property string builtinThemesDir: Quickshell.shellPath("assets/hyprlock-themes")
    readonly property string userThemesDir: Paths.absolutePath(GlobalConfig.lock.hyprlockThemesDir || "~/.config/caelestia/hyprlock-themes")
    readonly property string outputConfigPath: `${Paths.cache}/hyprlock.conf`
    readonly property bool isHyprlockBackend: GlobalConfig.lock.backend === LockBackend.Hyprlock

    property bool _pendingRegen: false
    property bool _pendingList: false

    signal generationFinished(bool ok)
    signal testLockRequested()

    function currentWallpaperPath(): string {
        let wp = Wallpapers.cleanPath(Wallpapers.actualCurrent || "");
        if (wp && Wallpapers.isVideo(wp))
            wp = Wallpapers.thumbFilePath(wp) || Wallpapers.fallback;
        return wp || Wallpapers.fallback;
    }

    function backgroundModeArg(): string {
        if (GlobalConfig.lock.hyprlockBackgroundMode === HyprlockBackgroundMode.Wallpaper)
            return "wallpaper";
        if (GlobalConfig.lock.hyprlockBackgroundMode === HyprlockBackgroundMode.Screenshot)
            return "screenshot";
        return "follow";
    }

    function animationPresetArg(): string {
        if (GlobalConfig.lock.hyprlockAnimation === HyprlockAnimationPreset.Snappy)
            return "snappy";
        if (GlobalConfig.lock.hyprlockAnimation === HyprlockAnimationPreset.ThemeDefault)
            return "theme";
        return "expressive";
    }

    function serializedPalette(): string {
        const p = Colours.current;
        return JSON.stringify({
            light: Colours.currentLight,
            m3surface: String(p.m3surface),
            m3surfaceDim: String(p.m3surfaceDim),
            m3surfaceBright: String(p.m3surfaceBright),
            m3surfaceContainerLowest: String(p.m3surfaceContainerLowest),
            m3surfaceContainerLow: String(p.m3surfaceContainerLow),
            m3surfaceContainer: String(p.m3surfaceContainer),
            m3surfaceContainerHigh: String(p.m3surfaceContainerHigh),
            m3surfaceContainerHighest: String(p.m3surfaceContainerHighest),
            m3onSurface: String(p.m3onSurface),
            m3onSurfaceVariant: String(p.m3onSurfaceVariant),
            m3outline: String(p.m3outline),
            m3outlineVariant: String(p.m3outlineVariant),
            m3primary: String(p.m3primary),
            m3onPrimary: String(p.m3onPrimary),
            m3primaryContainer: String(p.m3primaryContainer),
            m3onPrimaryContainer: String(p.m3onPrimaryContainer),
            m3secondary: String(p.m3secondary),
            m3onSecondary: String(p.m3onSecondary),
            m3secondaryContainer: String(p.m3secondaryContainer),
            m3onSecondaryContainer: String(p.m3onSecondaryContainer),
            m3tertiary: String(p.m3tertiary),
            m3onTertiary: String(p.m3onTertiary),
            m3tertiaryContainer: String(p.m3tertiaryContainer),
            m3onTertiaryContainer: String(p.m3onTertiaryContainer),
            m3error: String(p.m3error),
            m3onError: String(p.m3onError),
            m3errorContainer: String(p.m3errorContainer),
            m3onErrorContainer: String(p.m3onErrorContainer),
            m3scrim: String(p.m3scrim),
            m3shadow: String(p.m3shadow),
            m3inverseSurface: String(p.m3inverseSurface),
            m3inverseOnSurface: String(p.m3inverseOnSurface),
            m3inversePrimary: String(p.m3inversePrimary)
        });
    }

    function checkAvailability(): void {
        if (!whichProc.running)
            whichProc.running = true;
    }

    function refreshThemes(): void {
        checkAvailability();
        if (listProc.running) {
            _pendingList = true;
            return;
        }
        listing = true;
        listProc.command = [
            "python3",
            Quickshell.shellPath("scripts/caelestia-hyprlock.py"),
            "list",
            "--builtin-dir", root.builtinThemesDir,
            "--user-dir", root.userThemesDir
        ];
        listProc.running = true;
    }

    function scheduleGenerate(): void {
        if (isHyprlockBackend)
            regenTimer.restart();
    }

    function generateNow(): void {
        regenTimer.stop();
        if (genProc.running) {
            _pendingRegen = true;
            return;
        }
        generating = true;
        genProc.command = [
            "python3",
            Quickshell.shellPath("scripts/caelestia-hyprlock.py"),
            "generate",
            "--theme", GlobalConfig.lock.hyprlockTheme || "caelestia",
            "--builtin-dir", root.builtinThemesDir,
            "--user-dir", root.userThemesDir,
            "--output", root.outputConfigPath,
            "--wallpaper", root.currentWallpaperPath(),
            "--background-mode", root.backgroundModeArg(),
            "--animation-preset", root.animationPresetArg(),
            "--sync-colours", GlobalConfig.lock.hyprlockSyncColours ? "1" : "0",
            "--font", GlobalConfig.appearance.font.body.family || "Sans",
            "--font-clock", GlobalConfig.appearance.font.clock || GlobalConfig.appearance.font.body.family || "Sans",
            "--font-mono", GlobalConfig.appearance.font.mono.family || "Monospace",
            "--palette-json", root.serializedPalette()
        ];
        genProc.running = true;
    }

    function selectTheme(themeId: string): void {
        if (!themeId)
            return;
        GlobalConfig.lock.hyprlockTheme = themeId;
        regenTimer.stop();
        generateNow();
    }

    function openThemesFolder(): void {
        Quickshell.execDetached(["sh", "-c", "mkdir -p \"$1\" && exec xdg-open \"$1\"", "_", root.userThemesDir]);
    }

    function requestTestLock(): void {
        testLockRequested();
    }

    Component.onCompleted: {
        checkAvailability();
        refreshThemes();
        if (isHyprlockBackend)
            regenTimer.restart();
    }

    onIsHyprlockBackendChanged: {
        checkAvailability();
        if (isHyprlockBackend) {
            refreshThemes();
            generateNow();
        }
    }

    onUserThemesDirChanged: {
        refreshThemes();
        if (isHyprlockBackend)
            regenTimer.restart();
    }

    Connections {
        target: GlobalConfig.lock

        function onHyprlockThemeChanged(): void {
            if (root.isHyprlockBackend)
                regenTimer.restart();
        }

        function onHyprlockSyncColoursChanged(): void {
            if (root.isHyprlockBackend)
                regenTimer.restart();
        }

        function onHyprlockBackgroundModeChanged(): void {
            if (root.isHyprlockBackend)
                regenTimer.restart();
        }

        function onHyprlockAnimationChanged(): void {
            if (root.isHyprlockBackend)
                regenTimer.restart();
        }
    }

    Connections {
        target: Wallpapers

        function onActualCurrentChanged(): void {
            if (root.isHyprlockBackend)
                regenTimer.restart();
        }

        function onThumbExtracted(): void {
            if (root.isHyprlockBackend)
                regenTimer.restart();
        }
    }

    Connections {
        target: Colours

        function onCurrentLightChanged(): void {
            if (root.isHyprlockBackend)
                regenTimer.restart();
        }
    }

    Connections {
        target: Colours.current

        function onM3primaryChanged(): void {
            if (root.isHyprlockBackend)
                regenTimer.restart();
        }

        function onM3surfaceChanged(): void {
            if (root.isHyprlockBackend)
                regenTimer.restart();
        }

        function onM3onSurfaceChanged(): void {
            if (root.isHyprlockBackend)
                regenTimer.restart();
        }

        function onM3secondaryChanged(): void {
            if (root.isHyprlockBackend)
                regenTimer.restart();
        }
    }

    Connections {
        target: GlobalConfig.appearance.font.body

        function onFamilyChanged(): void {
            if (root.isHyprlockBackend)
                regenTimer.restart();
        }
    }

    Connections {
        target: GlobalConfig.appearance.font.mono

        function onFamilyChanged(): void {
            if (root.isHyprlockBackend)
                regenTimer.restart();
        }
    }

    Connections {
        target: GlobalConfig.appearance.font

        function onClockChanged(): void {
            if (root.isHyprlockBackend)
                regenTimer.restart();
        }
    }

    Timer {
        id: regenTimer

        interval: 150
        onTriggered: root.generateNow()
    }

    Process {
        id: whichProc

        command: ["which", "hyprlock"]
        onExited: exitCode => {
            root.hyprlockChecked = true;
            root.hyprlockAvailable = exitCode === 0;
        }
    }

    Process {
        id: listProc

        property bool parsedOutput: false

        command: [
            "python3",
            Quickshell.shellPath("scripts/caelestia-hyprlock.py"),
            "list",
            "--builtin-dir", root.builtinThemesDir,
            "--user-dir", root.userThemesDir
        ]

        onStarted: parsedOutput = false

        stdout: StdioCollector {
            onStreamFinished: {
                listProc.parsedOutput = true;
                try {
                    const data = JSON.parse(text);
                    if (Array.isArray(data.themes))
                        root.themes = data.themes;
                } catch (e) {
                    console.warn("HyprlockThemes: failed to parse theme list:", e);
                }
            }
        }

        onExited: () => {
            root.listing = false;
            if (root._pendingList) {
                root._pendingList = false;
                root.refreshThemes();
            }
        }
    }

    Process {
        id: genProc

        property bool receivedStdout: false
        property string lastStderr: ""

        onStarted: {
            receivedStdout = false;
            lastStderr = "";
        }

        stdout: StdioCollector {
            onStreamFinished: {
                genProc.receivedStdout = true;
                try {
                    const res = JSON.parse(text);
                    root.lastWarnings = Array.isArray(res.warnings) ? res.warnings : [];
                    root.lastError = res.error || "";
                    if (res.ok) {
                        root.activeThemeId = res.themeId || GlobalConfig.lock.hyprlockTheme || "caelestia";
                        root.activeThemeName = res.themeName || root.activeThemeId;
                        root.activeThemeDir = res.themeDir || root.activeThemeDir;
                        root.ready = true;
                        root.generationFinished(true);
                    } else {
                        root.ready = false;
                        root.generationFinished(false);
                    }
                } catch (e) {
                    root.lastError = `Invalid generator output: ${e}`;
                    root.ready = false;
                    root.generationFinished(false);
                }
            }
        }

        stderr: StdioCollector {
            onStreamFinished: genProc.lastStderr = text.trim()
        }

        onExited: exitCode => {
            root.generating = false;
            if (!genProc.receivedStdout && exitCode !== 0) {
                root.lastError = genProc.lastStderr || `Generator exited with code ${exitCode}`;
                root.ready = false;
                root.generationFinished(false);
            }
            if (root._pendingRegen) {
                root._pendingRegen = false;
                root.generateNow();
            }
        }
    }
}
