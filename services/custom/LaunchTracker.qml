pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Caelestia.Config
import qs.services

// Tracks app launches from the shell so windows that appear after the user
// switches workspaces are moved silently back to the workspace they were launched from.
Singleton {
    id: root

    readonly property int launchTimeoutMs: 15000
    readonly property int deferredClassDelayMs: 150

    property var _pending: []
    property var _deferredWindows: []
    property int _nextId: 1

    function normalize(value: string): string {
        return String(value || "").trim().toLowerCase().replace(/\.desktop$/, "");
    }

    function compact(value: string): string {
        return normalize(value).replace(/[^a-z0-9]/g, "");
    }

    function basenameOf(rawCmd: string): string {
        const cleaned = String(rawCmd || "").trim().replace(/^["']|["']$/g, "");
        const slash = cleaned.lastIndexOf("/");
        return normalize(slash >= 0 ? cleaned.slice(slash + 1) : cleaned);
    }

    function pushUnique(list: var, value: var): void {
        if (!list.includes(value))
            list.push(value);
    }

    function addToken(tokens: var, raw: string): void {
        const norm = normalize(raw);
        if (norm.length < 2)
            return;

        pushUnique(tokens, norm);

        const dot = norm.lastIndexOf(".");
        if (dot >= 0) {
            const tail = norm.slice(dot + 1);
            if (tail.length >= 2)
                pushUnique(tokens, tail);
        }

        const stripped = norm.replace(/-(bin|stable|beta|nightly|wayland|url-handler|desktop)$/, "");
        if (stripped.length >= 2)
            pushUnique(tokens, stripped);
    }

    function extractCommandTokens(tokens: var, command: var): void {
        if (!command || command.length === 0)
            return;

        const wrappers = ["env", "sh", "bash", "zsh", "fish", "dbus-launch", "prime-run", "gamemoderun", "mangohud", "uwsm", "app2unit"];
        let foundExec = false;
        let inFlatpakRun = false;

        for (let i = 0; i < command.length; i++) {
            const arg = String(command[i] || "").trim();
            if (!arg)
                continue;

            const flagMatch = arg.match(/^--?(?:class|name|app-id)=(.+)$/);
            if (flagMatch) {
                addToken(tokens, flagMatch[1]);
                continue;
            }

            if (inFlatpakRun && !arg.startsWith("-")) {
                addToken(tokens, arg);
                inFlatpakRun = false;
                continue;
            }

            if (foundExec)
                continue;

            if (/^[A-Za-z_][A-Za-z0-9_]*=/.test(arg))
                continue;

            const base = basenameOf(arg);
            if (!base)
                continue;

            if (wrappers.includes(base))
                continue;

            foundExec = true;
            addToken(tokens, base);

            if (base === "flatpak") {
                const next = String(command[i + 1] || "").trim();
                if (next === "run") {
                    inFlatpakRun = true;
                    i++;
                }
            }
        }
    }

    function resolveTargetWorkspace(screenOrMonitor: var): int {
        let mon = null;
        if (screenOrMonitor) {
            if (screenOrMonitor.activeWorkspace !== undefined || screenOrMonitor.lastIpcObject !== undefined)
                mon = screenOrMonitor;
            else if (screenOrMonitor.name !== undefined)
                mon = Hypr.monitorFor(screenOrMonitor);
        }
        if (!mon)
            mon = Hypr.focusedMonitor;

        const id = Number(mon?.activeWorkspace?.id ?? mon?.lastIpcObject?.activeWorkspace?.id ?? mon?.activeWorkspace?.address ?? Hypr.activeWsNumber ?? 0);
        return id > 0 ? id : 0;
    }

    function currentFocusedWsId(): int {
        const id = Number(Hypr.focusedMonitor?.activeWorkspace?.id ?? Hypr.focusedMonitor?.lastIpcObject?.activeWorkspace?.id ?? Hypr.focusedMonitor?.activeWorkspace?.address ?? Hypr.activeWsNumber ?? 0);
        return id > 0 ? id : 0;
    }

    function pruneExpired(): void {
        if (_pending.length === 0)
            return;

        const now = Date.now();
        const active = _pending.filter(p => p.expiresAt > now);
        if (active.length !== _pending.length)
            _pending = active;

        if (_pending.length === 0 && pruneTimer.running)
            pruneTimer.stop();
    }

    function recordVisitedWorkspace(wsId: int): void {
        if (wsId <= 0 || _pending.length === 0)
            return;

        for (const p of _pending)
            pushUnique(p.visitedWs, wsId);
    }

    function trackEntry(entry: DesktopEntry, screenOrMonitor: var, action: var): void {
        if (!entry)
            return;

        pruneExpired();

        const targetWs = resolveTargetWorkspace(screenOrMonitor);
        if (targetWs <= 0)
            return;

        const tokens = [];
        addToken(tokens, entry.id);
        addToken(tokens, entry.startupClass);
        extractCommandTokens(tokens, entry.command);
        if (action && action.command)
            extractCommandTokens(tokens, action.command);
        if (entry.runInTerminal)
            extractCommandTokens(tokens, GlobalConfig.general.apps.terminal);

        const visitedWs = [targetWs];
        const focusedWs = currentFocusedWsId();
        if (focusedWs > 0)
            pushUnique(visitedWs, focusedWs);

        _pending = [..._pending, {
            id: _nextId++,
            entryId: normalize(entry.id),
            targetWs: targetWs,
            tokens: tokens,
            nameCompact: compact(entry.name),
            visitedWs: visitedWs,
            expiresAt: Date.now() + launchTimeoutMs
        }];

        if (!pruneTimer.running)
            pruneTimer.start();
    }

    function matchesPending(pending: var, winClass: string): bool {
        const cls = normalize(winClass);
        if (!cls)
            return false;

        const dot = cls.lastIndexOf(".");
        const clsLast = dot >= 0 ? cls.slice(dot + 1) : cls;

        if (pending.tokens.includes(cls) || (clsLast.length >= 3 && pending.tokens.includes(clsLast)))
            return true;

        if (pending.entryId) {
            const guessed = DesktopEntries.heuristicLookup(winClass);
            if (guessed && normalize(guessed.id) === pending.entryId)
                return true;
        }

        for (const tok of pending.tokens) {
            if (tok.length < 3)
                continue;
            if (cls.startsWith(`${tok}-`) || cls.startsWith(`${tok}_`))
                return true;
            if (clsLast.startsWith(`${tok}-`) || clsLast.startsWith(`${tok}_`))
                return true;
            if (tok.startsWith(`${cls}-`) || tok.startsWith(`${cls}_`))
                return true;
        }

        const clsCompact = compact(winClass);
        return pending.nameCompact.length >= 4 && clsCompact === pending.nameCompact;
    }

    function resolveOpenedWsId(wsName: string): int {
        if (!wsName || wsName.startsWith("special:"))
            return -1;

        const ws = Hypr.workspaces.values.find(w => w.name === wsName);
        const wsNum = Number(ws?.id ?? ws?.address ?? 0);
        if (wsNum > 0)
            return wsNum;

        const parsed = parseInt(wsName, 10);
        return parsed > 0 ? parsed : -1;
    }

    function handleWindow(addr: string, wsName: string, winClass: string): bool {
        pruneExpired();
        if (_pending.length === 0 || !addr || !winClass)
            return false;

        const idx = _pending.findIndex(p => matchesPending(p, winClass));
        if (idx < 0)
            return false;

        const pending = _pending[idx];
        const next = _pending.slice();
        next.splice(idx, 1);
        _pending = next;

        if (_pending.length === 0 && pruneTimer.running)
            pruneTimer.stop();

        if (wsName.startsWith("special:"))
            return true;

        const openedWsId = resolveOpenedWsId(wsName);
        if (openedWsId <= 0 || openedWsId === pending.targetWs)
            return true;

        if (openedWsId === currentFocusedWsId() || pending.visitedWs.includes(openedWsId))
            Hypr.moveWindowToWorkspace(addr, pending.targetWs);

        return true;
    }

    function processDeferredWindows(): void {
        pruneExpired();
        if (_pending.length === 0 || _deferredWindows.length === 0) {
            _deferredWindows = [];
            return;
        }

        const remaining = [];
        let needsRetry = false;

        for (const item of _deferredWindows) {
            const toplevel = Hypr.toplevels.values.find(t => String(t.address || "").replace(/^0x/, "") === item.addr);
            const ipc = toplevel?.lastIpcObject;
            const winClass = String(ipc?.class || ipc?.initialClass || "").trim();
            const wsName = String(ipc?.workspace?.name || item.wsName || "");

            if (winClass) {
                handleWindow(item.addr, wsName, winClass);
            } else if (item.attempts < 4) {
                remaining.push({
                    addr: item.addr,
                    wsName: wsName,
                    attempts: item.attempts + 1
                });
                needsRetry = true;
            }
        }

        _deferredWindows = remaining;
        if (needsRetry && _pending.length > 0) {
            Hyprland.refreshToplevels();
            deferredTimer.restart();
        }
    }

    Timer {
        id: pruneTimer

        interval: 2000
        repeat: true
        onTriggered: root.pruneExpired()
    }

    Timer {
        id: deferredTimer

        interval: root.deferredClassDelayMs
        repeat: false
        onTriggered: root.processDeferredWindows()
    }

    Connections {
        function onRawEvent(event: HyprlandEvent): void {
            const name = event.name;

            if (name === "workspacev2") {
                const wsId = parseInt(String(event.data || "").split(",")[0] ?? "", 10);
                if (wsId > 0)
                    root.recordVisitedWorkspace(wsId);
            } else if (name === "focusedmonv2") {
                const parts = String(event.data || "").split(",");
                const wsId = parseInt(parts[1] ?? "", 10);
                if (wsId > 0)
                    root.recordVisitedWorkspace(wsId);
            } else if (name === "workspace" || name === "focusedmon") {
                const wsId = root.currentFocusedWsId();
                if (wsId > 0)
                    root.recordVisitedWorkspace(wsId);
            } else if (name === "openwindow") {
                if (root._pending.length === 0)
                    return;

                const data = String(event.data || "");
                const c1 = data.indexOf(",");
                if (c1 < 0)
                    return;
                const c2 = data.indexOf(",", c1 + 1);
                if (c2 < 0)
                    return;
                const c3 = data.indexOf(",", c2 + 1);

                const addr = data.slice(0, c1).trim().replace(/^0x/, "");
                const wsName = data.slice(c1 + 1, c2).trim();
                const winClass = (c3 >= 0 ? data.slice(c2 + 1, c3) : data.slice(c2 + 1)).trim();

                if (!addr)
                    return;

                if (winClass) {
                    root.handleWindow(addr, wsName, winClass);
                } else {
                    root._deferredWindows = [...root._deferredWindows, {
                        addr: addr,
                        wsName: wsName,
                        attempts: 0
                    }];
                    Hyprland.refreshToplevels();
                    deferredTimer.restart();
                }
            }
        }

        target: Hyprland
    }
}
