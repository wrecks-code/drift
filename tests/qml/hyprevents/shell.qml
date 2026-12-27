import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import "parts/windowTitle"
import "kit/qs/look.js" as L

// drift · Window Title in real Quickshell on three monitors (DP-4, DP-6, DP-5) against a stand-in
// Hyprland that sends events (tests/qml/fake_hypr.py, data in bin/drift_lib/testing.py
// EVENTS_HYPR): Brave opens on the middle monitor's workspace 30, which Quickshell
// has not tracked. Quickshell drops the openwindow ("not previously tracked") and makes the
// toplevel from activewindowv2 alone: no title, no workspace, and the monitor's workspace null
// after a focusedmon. The middle bar still names Brave (from Hyprland's own answer), follows a new
// title, and the other bars keep theirs.
ShellRoot {
    id: shell

    Variants {
        id: bars
        model: Quickshell.screens
        Item {
            required property var modelData
            readonly property Widget widget: Widget {
                conf: ({ titleMode: "title" })
                look: L.defaults
                bar: ({ screen: modelData })
            }
        }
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

        function bar(name) {
            const it = bars.instances.find(i => i.modelData.name === name);
            return it ? it.widget.focusedData : null;
        }
        function check(name, ok, info) {
            run.check(name, ok, info);
        }
        function state(name) {
            const f = bar(name);
            return f ? `${f.shownWindow?.address ?? "none"} "${f.windowTitle}"` : "no bar";
        }
        Timer {
            running: true
            interval: 30000
            onTriggered: {
                console.log("DRIFT-TEST FAIL timed out");
                console.log("DRIFT-TEST RESULT pass=" + t.pass + " fail=" + (t.fail + 1));
                Qt.exit(1);
            }
        }

        readonly property string brave: "0x5adf7847cba0"
        function withBrave(title) {
            const d = JSON.parse(data.text());
            d.clients = d.clients.filter(c => c.address !== brave).map(c => Object.assign(c, { focusHistoryID: 1 }));
            d.clients.push({ address: brave, mapped: true, hidden: false, monitor: 1, workspace: { id: 30, name: "30" }, class: "brave-browser", title: title, pid: 2, size: [1200, 800], at: [0, 0], focusHistoryID: 0, tags: [] });
            d.monitors.forEach(m => m.focused = m.name === "DP-6");
            data.setText(JSON.stringify(d));
        }

        // Brave moved to the right monitor's workspace 51 (a Landing click, a keybind, a drag).
        function moveBrave() {
            const d = JSON.parse(data.text());
            const c = d.clients.find(c => c.address === brave);
            c.workspace = { id: 51, name: "51" };
            c.monitor = 2;
            d.clients.forEach(o => o.focusHistoryID = o === c ? 0 : 1);
            d.monitors.forEach(m => m.focused = m.name === "DP-5");
            data.setText(JSON.stringify(d));
        }

        function openOnTracked() {
            const d = JSON.parse(data.text());
            d.clients.forEach(o => o.focusHistoryID = 1);
            d.clients.push({ address: "0xaa", mapped: true, hidden: false, monitor: 0, workspace: { id: 11, name: "11" }, class: "kitty", title: "Terminal", pid: 3, size: [1200, 800], at: [0, 0], focusHistoryID: 0, tags: [] });
            d.monitors.forEach(m => m.focused = m.name === "DP-4");
            data.setText(JSON.stringify(d));
        }
        function moveKitty() {
            const d = JSON.parse(data.text());
            const c = d.clients.find(c => c.address === "0xaa");
            c.workspace = { id: 51, name: "51" };
            c.monitor = 2;
            d.clients.forEach(o => o.focusHistoryID = o === c ? 0 : 1);
            d.monitors.forEach(m => m.focused = m.name === "DP-5");
            data.setText(JSON.stringify(d));
        }

        Component.onCompleted: run.steps([
            // the right bar names Holiday video
            [() => bar("DP-5")?.windowTitle === "Holiday video", () => {
                t.check("start: the middle bar shows nothing on its empty workspace", bar("DP-6")?.shownWindow === null, state("DP-6"));
                t.withBrave("Example - A page with a longer title - Brave");
                events.send(["openwindow>>5adf7847cba0,30,brave-browser,Example - A page with a longer title - Brave", "activewindow>>brave-browser,Example - A page with a longer title - Brave", "activewindowv2>>5adf7847cba0", "focusedmon>>DP-6,30", "focusedmonv2>>DP-6,30"]);
            }],
            // Quickshell has the window without a workspace
            [() => Hyprland.toplevels.values.some(w => "0x" + w.address === t.brave), () => {
                const w = Hyprland.toplevels.values.find(w => "0x" + w.address === t.brave);
                t.check("Quickshell: the toplevel of an openwindow for an untracked workspace has no title and no workspace", w.title === "" && !w.workspace, JSON.stringify(w.title) + " " + w.workspace);
            }],
            // the middle bar names Brave
            [() => bar("DP-6")?.windowTitle.startsWith("Example - A page with a longer title"), () => {
                t.check("the middle bar: Brave's app id from Hyprland's class", bar("DP-6").liveAppId === "brave-browser", bar("DP-6").liveAppId);
                t.check("the right bar keeps Holiday video", bar("DP-5").windowTitle === "Holiday video", state("DP-5"));
                t.check("the left bar stays empty", bar("DP-4").shownWindow === null, state("DP-4"));
                t.withBrave("Drift - Brave");
                events.send(["windowtitlev2>>5adf7847cba0,Drift - Brave"]);
            }],
            // the middle bar follows Brave's new title
            [() => bar("DP-6")?.windowTitle.startsWith("Drift"), () => {
                events.send(["focusedmon>>DP-5,51", "focusedmonv2>>DP-5,51", "activewindowv2>>77"]);
            }],
            // the focus moves to the right monitor
            [() => Hyprland.focusedMonitor?.name === "DP-5", () => {
                t.check("the middle bar keeps Brave when another monitor has the focus", bar("DP-6").windowTitle.startsWith("Drift"), state("DP-6"));
                t.moveBrave();
                events.send(["movewindow>>5adf7847cba0,51", "movewindowv2>>5adf7847cba0,51,51", "activewindowv2>>5adf7847cba0"]);
            }],
            // Both bars answer the move each on their own signals: under load the middle one lets go a
            // moment after the right one names Brave, so the step waits for both (the check below still
            // says which one it was if the wait runs out).
            // the right bar names Brave and the middle bar lets go of it
            [() => bar("DP-5")?.windowTitle.startsWith("Drift") && bar("DP-6")?.shownWindow === null, () => {
                t.check("the middle bar names nothing once Brave has moved to the right monitor", bar("DP-6").shownWindow === null, state("DP-6"));
            }],
            // Quickshell has the tracked-workspace window
            [() => { t.openOnTracked(); return true; }, () => {
                events.send(["openwindow>>aa,11,kitty,Terminal", "activewindow>>kitty,Terminal", "activewindowv2>>aa", "focusedmon>>DP-4,11", "focusedmonv2>>DP-4,11"]);
            }],
            // the left bar names the terminal
            [() => bar("DP-4")?.windowTitle === "Terminal", () => {
                Hyprland.refreshToplevels();
            }],
            // Quickshell has read the terminal's JSON
            [() => Hyprland.toplevels.values.find(w => "0x" + w.address === "0xaa")?.lastIpcObject?.workspace?.name === "11", () => {
                const w = Hyprland.toplevels.values.find(w => "0x" + w.address === "0xaa");
                t.check("Quickshell: the terminal sits on workspace 11", w?.workspace?.name === "11", w?.workspace?.name);
                t.moveKitty();
                events.send(["movewindow>>aa,51", "movewindowv2>>aa,51,51", "activewindowv2>>aa", "focusedmon>>DP-5,51", "focusedmonv2>>DP-5,51"]);
            }],
            // the terminal is on workspace 51 for Quickshell and the left bar lets go of it
            [() => Hyprland.toplevels.values.find(w => "0x" + w.address === "0xaa")?.workspace?.name === "51" && bar("DP-4")?.shownWindow === null, () => {
                const ws = Hyprland.workspaces.values.find(w => w.name === "11");
                const k = Hyprland.toplevels.values.find(w => "0x" + w.address === "0xaa");
                t.check("Quickshell: the terminal's JSON still names workspace 11 after the move (why the bar must not read it first)", k.lastIpcObject?.workspace?.name === "11", k.lastIpcObject?.workspace?.name);
                t.check("Quickshell: workspace 11 no longer lists the terminal", !(ws?.toplevels?.values ?? []).some(w => "0x" + w.address === "0xaa"), "listed");
                t.check("the left bar names nothing once its window has moved", bar("DP-4").shownWindow === null, state("DP-4"));
            }]
        ])
    }
}
