pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import qs.components.misc
import qs.services

Scope {
    id: root

    property alias lock: lock
    readonly property bool useHyprlock: GlobalConfig.lock.backend === LockBackend.Hyprlock && HyprlockThemes.hyprlockAvailable
    property bool hyprlockActive: false
    readonly property bool locked: lock.locked || hyprlockActive

    property double _hyprlockStartMs: 0
    property bool _lockPendingHyprlock: false
    property bool _pendingUseTransition: false

    function _launchHyprlockNow(): void {
        if (root.locked || hyprlockProc.running) {
            transition.cancel();
            return;
        }
        root._hyprlockStartMs = Date.now();
        root.hyprlockActive = true;
        hyprlockProc.running = true;
    }

    function _beginHyprlockLock(withTransition: bool): void {
        if (root.locked || hyprlockProc.running || root._lockPendingHyprlock || transition.phase === "locking")
            return;

        root._pendingUseTransition = withTransition && GlobalConfig.lock.hyprlockTransitions;
        if (HyprlockThemes.ready && !HyprlockThemes.generating) {
            if (root._pendingUseTransition)
                transition.playLockIntro();
            else
                _launchHyprlockNow();
        } else {
            root._lockPendingHyprlock = true;
            if (!HyprlockThemes.generating)
                HyprlockThemes.generateNow();
        }
    }

    function lockSession(): void {
        if (root.locked || hyprlockProc.running || root._lockPendingHyprlock || transition.phase === "locking")
            return;

        if (root.useHyprlock) {
            _beginHyprlockLock(true);
            return;
        }

        lock.locked = true;
    }

    function lockSessionImmediate(): void {
        if (root.locked || hyprlockProc.running || root._lockPendingHyprlock || transition.phase === "locking")
            return;

        if (root.useHyprlock) {
            _beginHyprlockLock(false);
            return;
        }

        lock.locked = true;
    }

    function unlockSession(): void {
        root._lockPendingHyprlock = false;
        if (transition.phase === "locking")
            transition.cancel();
        if (lock.locked)
            lock.unlock();
        if (hyprlockProc.running || root.hyprlockActive)
            Quickshell.execDetached(["pkill", "-USR1", "-x", "hyprlock"]);
    }

    onLockedChanged: SoundEffects.play(locked ? "screenLock" : "screenUnlock")

    WlSessionLock {
        id: lock

        signal unlock

        LockSurface {
            lock: lock
            pam: pam
        }
    }

    // NOTE(fork): published so anything outside the lock can tell the session is locked, e.g. the
    // notch's island, which must not claim a notification's popup while nothing of the notch shows
    Binding {
        target: ShellState
        property: "sessionLocked"
        value: root.locked
    }

    Pam {
        id: pam

        lock: lock
    }

    HyprlockTransition {
        id: transition

        onReadyToLock: root._launchHyprlockNow()
    }

    Connections {
        target: HyprlockThemes

        function onGenerationFinished(ok: bool): void {
            if (!root._lockPendingHyprlock)
                return;
            root._lockPendingHyprlock = false;
            if (ok && root.useHyprlock) {
                if (root._pendingUseTransition)
                    transition.playLockIntro();
                else
                    root._launchHyprlockNow();
            } else {
                transition.cancel();
                lock.locked = true;
                Toaster.toast(
                    Tr.tr("Hyprlock config error"),
                    Tr.tr("Fell back to Caelestia lock screen"),
                    "lock",
                    Toast.Warning
                );
            }
        }

        function onTestLockRequested(): void {
            root.lockSession();
        }
    }

    Process {
        id: hyprlockProc

        property string lastStderr: ""

        command: [
            "sh",
            "-c",
            "if pgrep -x hyprlock >/dev/null 2>&1; then exit 42; fi; cd \"$1\" 2>/dev/null || true; exec hyprlock -c \"$2\"",
            "_",
            HyprlockThemes.activeThemeDir,
            HyprlockThemes.outputConfigPath
        ]

        stderr: StdioCollector {
            onStreamFinished: hyprlockProc.lastStderr = text.trim()
        }

        onStarted: lastStderr = ""

        onExited: exitCode => {
            const elapsed = Date.now() - root._hyprlockStartMs;
            if (exitCode === 42) {
                console.warn("Lock: hyprlock is already running; ignoring duplicate launch");
                transition.cancel();
                root.hyprlockActive = false;
                return;
            }

            if (exitCode !== 0 && elapsed < 2500) {
                console.warn(`Lock: hyprlock exited early (${exitCode}): ${hyprlockProc.lastStderr}`);
                transition.cancel();
                // Engage Caelestia lock before clearing hyprlockActive so root.locked stays true seamlessly
                lock.locked = true;
                root.hyprlockActive = false;
                Toaster.toast(
                    Tr.tr("Hyprlock failed to start"),
                    Tr.tr("Switched back to Caelestia lock screen (exit %1)").arg(exitCode),
                    "lock",
                    Toast.Warning
                );
                return;
            }

            root.hyprlockActive = false;
            if (exitCode === 0 && GlobalConfig.lock.hyprlockTransitions && elapsed >= 400)
                transition.playUnlockOutro();
        }
    }

    // Warm up the screencopy backend per monitor (including monitors reconnected after DPMS/hotplug)
    // while unlocked so lock surfaces on secondary displays can capture immediately. Each loader
    // unloads as soon as a frame arrives or after a brief timeout.
    Variants {
        model: Quickshell.screens.filter(s => s && s.name !== "")

        Loader {
            id: warmupLoader

            required property ShellScreen modelData
            property bool done: false

            asynchronous: true
            active: !root.locked && !done && !root.useHyprlock && (modelData?.name ?? "") !== ""

            Timer {
                running: warmupLoader.active
                interval: 2000
                onTriggered: warmupLoader.done = true
            }

            sourceComponent: ScreencopyView {
                captureSource: warmupLoader.modelData
                onHasContentChanged: {
                    if (hasContent)
                        warmupLoader.done = true;
                }
            }
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "lock"
        description: "Lock the current session"
        onPressed: root.lockSession()
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "unlock"
        description: "Unlock the current session"
        onPressed: root.unlockSession()
    }

    IpcHandler {
        function lock(): void {
            root.lockSession();
        }

        function unlock(): void {
            root.unlockSession();
        }

        function isLocked(): bool {
            return root.locked;
        }

        target: "lock"
    }
}
