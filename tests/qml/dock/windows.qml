import QtQuick
import QtTest
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import "standins.js" as StandIns
import "kit/qs"

// Headless test of the dock on three monitors: one dock per monitor with the windows
// Hyprland reports there, the hide modes ("smart": down under a window that covers it, "always",
// "never"), and the model: a window that opens adds its app's icon, one that closes takes it away
// once its leave has played, a pinned app stays. `drift test` runs it offscreen with three screens
// named like a laptop's (DP-4, DP-9, DP-6), surfaces/dock next to it with its windows as
// StandInPanel, and a stand-in Hyprland (tests/qml/fake_hypr.py, data in bin/drift_lib/testing.py
// DOCK_HYPR) that sends what the test writes to its events file.
ShellRoot {
    id: shell

    // As surfaces/dock/shell.qml: lastIpcObject (monitor, workspace, geometry) only updates on refresh.
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (!refresh.running)
                refresh.start();
        }
    }
    Timer {
        id: refresh
        interval: 60
        onTriggered: Hyprland.refreshToplevels()
    }
    Component.onCompleted: Hyprland.refreshToplevels()

    Variants {
        id: docks
        model: Quickshell.screens
        Dock {}
    }

    FileView {
        id: data
        path: Quickshell.env("DRIFT_TEST_HYPR") + "/data.json"
        blockAllReads: true
        blockWrites: true
        printErrors: false
    }
    FileView {
        id: events
        path: Quickshell.env("DRIFT_TEST_HYPR") + "/events"
        blockAllReads: true
        blockWrites: true
        printErrors: false
        property string sent: ""
        function send(lines) {
            sent += lines.map(l => l + "\n").join("");
            setText(sent);
        }
    }

    TestRun {
        id: run
        // Each step waits for its condition; past this it runs anyway, so its checks fail.
        patience: 8000
    }

    Item {
        id: t
        property real leftAt: 0

        function check(name, ok, info) {
            run.check(name, ok, info);
        }

        function dock(name) {
            return docks.instances.find(d => d.screen?.name === name) ?? null;
        }
        function findAll(item, test, out) {
            if (!item)
                return out;
            if (test(item))
                out.push(item);
            for (const c of item.children)
                findAll(c, test, out);
            return out;
        }
        // The icons a monitor's dock holds, in their order: "key" or "key(leaving)". By the icon's
        // host (its Dock): an offscreen window's own screen is not the one it was given.
        function icons(name) {
            const d = t.dock(name);
            const all = [];
            for (const w of StandIns.windows)
                t.findAll(w.contentItem, o => o.host === d && o.leaving !== undefined && o.key !== undefined, all);
            return all.sort((a, b) => a.index - b.index).map(i => i.key + (i.leaving ? "(leaving)" : "")).join(",");
        }
        function shownOn() {
            return ["DP-4", "DP-9", "DP-6"].filter(n => t.dock(n)?.shown).join(",");
        }
        function setData(change) {
            data.reload();
            const d = JSON.parse(data.text());
            change(d);
            data.setText(JSON.stringify(d));
        }
        function client(addr, monitor, ws, cls, at, size) {
            return { address: "0x" + addr, mapped: true, hidden: false, monitor: monitor, workspace: { id: ws, name: String(ws) }, class: cls, title: cls, pid: 0, size: size, at: at, focusHistoryID: 9, fullscreen: 0, floating: true };
        }

        Component.onCompleted: run.steps([
            [() => t.icons("DP-9") === "dt-editor,dt-browser" && t.icons("DP-4") === "dt-chat", () => {
                    t.check("DP-9: its own windows' apps", t.icons("DP-9") === "dt-editor,dt-browser", t.icons("DP-9"));
                    t.check("DP-4: its own", t.icons("DP-4") === "dt-chat", t.icons("DP-4"));
                    t.check("DP-6: no window, no app, no dock", t.icons("DP-6") === "" && !t.dock("DP-6").shown, t.icons("DP-6"));
                }],
            [() => t.shownOn() === "DP-9", () => {
                    t.check("smart: DP-4's window covers the dock, it is down", !t.dock("DP-4").shown && t.dock("DP-4").overlapped);
                    t.check("smart: DP-9's windows leave it free, it is up", t.dock("DP-9").shown && !t.dock("DP-9").overlapped);
                    // A new window on DP-9: its app joins the dock.
                    t.setData(d => d.clients.push(t.client("c1", 1, 11, "drift-test-new", [2660, 100], [800, 600])));
                    events.send(["openwindow>>c1,11,drift-test-new,drift-test-new"]);
                }],
            [() => t.icons("DP-9") === "dt-editor,dt-browser,drift-test-new", () => {
                    t.check("the new app at the end, the others where they were", t.icons("DP-9") === "dt-editor,dt-browser,drift-test-new", t.icons("DP-9"));
                    t.check("the other docks unchanged", t.icons("DP-4") === "dt-chat", t.icons("DP-4"));
                    DockState.setPinned(["dt-browser"]);
                }],
            [() => t.icons("DP-9").startsWith("dt-browser,"), () => {
                    t.check("pinned first, then the running ones", t.icons("DP-9") === "dt-browser,dt-editor,drift-test-new", t.icons("DP-9"));
                    t.check("a pinned app shows on the other docks too", t.icons("DP-4") === "dt-browser,dt-chat" && t.icons("DP-6") === "dt-browser", t.icons("DP-4") + " | " + t.icons("DP-6"));
                    t.setData(d => d.clients = d.clients.filter(c => c.address !== "0xc1"));
                    events.send(["closewindow>>c1"]);
                }],
            [() => t.icons("DP-9") === "dt-browser,dt-editor", () => {
                    t.check("gone once its leave played", t.icons("DP-9") === "dt-browser,dt-editor", t.icons("DP-9"));
                    DockState.setPinned([]);
                    DriftSettings.set("driftDock", "hideMode", "always");
                }],
            [() => t.shownOn() === "", () => {
                    t.check("always: no dock up while nothing holds it", t.shownOn() === "", t.shownOn());
                    t.dock("DP-9").reveal();
                    t.check("a reveal (the pointer at the edge) brings it up", t.dock("DP-9").shown);
                    DriftSettings.set("driftDock", "hideMode", "never");
                }],
            [() => t.shownOn() === "DP-4,DP-9", () => {
                    t.check("never: also under DP-4's window", t.dock("DP-4").shown && t.dock("DP-4").overlapped);
                    t.check("never: still none where no app is", !t.dock("DP-6").shown);
                    DriftSettings.set("driftDock", "hideMode", "sometimes");
                }],
            [() => Config.hideMode === "smart" && t.shownOn() === "DP-9", () => {
                    // A value that is not one of the declared choices is the default (smart), as on the bar.
                    t.check("an unknown hideMode is the default, smart", Config.hideMode === "smart" && t.shownOn() === "DP-9", t.shownOn());
                    DriftSettings.set("driftDock", "hideAfterMs", 1500);
                    DriftSettings.set("driftDock", "hideMode", "always");
                }],
            [() => Config.hideMode === "always" && Config.hideAfterMs === 1500 && t.shownOn() === "", () => {
                    t.dock("DP-9").reveal();
                    t.dock("DP-9").pointerLeft();
                    t.leftAt = Date.now();
                }],
            [() => !t.dock("DP-9").shown, () => {
                    const after = Date.now() - t.leftAt;
                    t.check("hide after 1.5 s: up until it passed, then down", after >= 1400, after);
                    DriftSettings.set("driftDock", "showAfterMs", 500);
                }],
            [() => Config.showAfterMs === 500, () => {
                    t.dock("DP-9").edgeTouched();
                    t.check("show after 0.5 s: not up at the first touch", !t.dock("DP-9").shown);
                }],
            [() => t.dock("DP-9").shown, () => {
                    t.check("show after 0.5 s: up once the pointer rested", t.dock("DP-9").shown);
                }]
        ])
    }
}
