import QtQuick
import Quickshell
import Quickshell.Hyprland
import "kit/qs"
import "kit/qs/hypr.js" as Hypr
import "watch.js" as Watch
import "workspaces.js" as W

// Renamed workspaces: Quickshell's own workspace ids are -1, the names are right, and it
// has no monitor objects. fake_hypr.py "renamed" (tests/unit/test_hyprquery.py) makes it the way
// the dock once did: a refresh from QML before Quickshell's own first read (kit/qs/hypr.js).
// The bar's dots, the dock's windows and the window title's memory must still be right, because
// they take ids from Hyprland's JSON (HyprQuery) and match Quickshell's objects by name only.
ShellRoot {
    id: t

    property int pass: 0
    property int fail: 0

    function check(name, ok, detail) {
        if (ok)
            pass++;
        else
            fail++;
        console.log((ok ? "PASS " : "FAIL ") + name + (ok ? "" : " :: " + detail));
    }
    function finish() {
        console.log("DRIFT-TEST RESULT pass=" + pass + " fail=" + fail);
        Qt.exit(fail > 0 ? 1 : 0);
    }

    // What the dock did in Component.onCompleted once.
    Component.onCompleted: {
        Hyprland.refreshMonitors();
        Hyprland.refreshWorkspaces();
        wait.start();
    }

    // Until Quickshell has read the windows (it does after its late j/status), at most 5 s.
    property int tries: 0
    Timer {
        id: wait
        interval: 50
        repeat: true
        onTriggered: {
            t.tries++;
            if (Hyprland.toplevels.values.length === 3 || t.tries > 100) {
                stop();
                t.quickshellState();
            }
        }
    }

    function quickshellState() {
        const ws = Hyprland.workspaces.values;
        const names = ws.map(w => w.name).sort();
        check("the fake reproduces it: Quickshell's workspaces have their names", JSON.stringify(names) === JSON.stringify(["chat", "ide", "web"]), JSON.stringify(names));
        check("the fake reproduces it: every Quickshell workspace id is -1", ws.length > 0 && ws.every(w => w.id === -1), JSON.stringify(ws.map(w => w.id)));
        check("the fake reproduces it: Quickshell has no monitor objects", Hyprland.monitors.values.length === 0, Hyprland.monitors.values.length);

        // windowTitle (parts/windowTitle/Focused.qml) remembers windows by workspace name.
        const top = Hyprland.toplevels.values.find(x => x.lastIpcObject?.address === "0x11");
        check("a window's Quickshell workspace has its name", top?.workspace?.name === "web", top?.workspace?.name);
        query.run();
    }

    HyprQuery {
        id: query
        what: ["workspaces", "monitors"]
        tag: "names-test"
        onDone: r => {
            check("HyprQuery reads the fake", !!r && r.monitors.length === 2, JSON.stringify(r));
            if (!r)
                return t.finish();

            // The bar's dots (surfaces/bar/bar/Workspaces.qml): Hyprland's ids, the active one marked.
            const dots = W.forMonitor(r.workspaces, r.monitors, "DP-1");
            check("the bar shows DP-1's workspaces 21 and 22 with 21 active", JSON.stringify(dots) === JSON.stringify([{ id: 21, active: true }, { id: 22, active: false }]), JSON.stringify(dots));
            check("the bar shows DP-2's workspaces 121 and 122 with 121 active", JSON.stringify(W.forMonitor(r.workspaces, r.monitors, "DP-2")) === JSON.stringify([{ id: 121, active: true }, { id: 122, active: false }]), JSON.stringify(W.forMonitor(r.workspaces, r.monitors, "DP-2")));

            // The dock (surfaces/dock/Dock.qml): its monitor and active workspace from the JSON,
            // its windows from Quickshell's toplevels' own JSON.
            const m = Watch.monitorState(r.monitors, "DP-2");
            check("the dock on DP-2 finds its monitor 1 and active workspace 121", m?.id === 1 && m?.activeWsId === 121, JSON.stringify(m));
            const wins = Hyprland.toplevels.values.filter(x => Hypr.isRealWindow(x.lastIpcObject ?? {}) && Watch.onDock(x.lastIpcObject, m.id, m.activeWsId, "workspace"));
            check("the dock on DP-2 shows the window on web, not the one on ide", wins.length === 1 && wins[0].lastIpcObject.address === "0x11", JSON.stringify(wins.map(x => x.lastIpcObject?.address)));
            // What it did instead once: the active workspace of Quickshell's monitor, which has none
            // here (-1), so no window matched and the dock disappeared.
            const qsActive = Hyprland.monitors.values.find(x => x.name === "DP-2")?.activeWorkspace?.id ?? -1;
            check("Quickshell's own monitor has no active workspace id", qsActive === -1, qsActive);

            check("the focused monitor comes from the JSON", Hypr.focusedName(r.monitors) === "DP-1", Hypr.focusedName(r.monitors));
            t.finish();
        }
    }
}
