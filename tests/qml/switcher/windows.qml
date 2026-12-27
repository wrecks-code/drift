import QtQuick
import QtTest
import Quickshell
import Quickshell.Io
import "standins.js" as StandIns

// Headless test of the window switcher on three monitors with real keys and clicks: it opens
// on the monitor under the pointer, Tab / Shift+Tab and the arrows move the pick, Enter focuses it,
// Escape, a click outside the panel and one on another monitor switch nothing, a quick tap switches
// without the panel.
// `drift test` runs it offscreen with three screens named like a laptop's (DP-4, DP-9,
// DP-6), surfaces/switcher next to it with its windows as StandInPanel, and a stand-in Hyprland
// (tests/qml/fake_hypr.py, data in bin/drift_lib/testing.py SWITCHER_HYPR) that logs each dispatch.
ShellRoot {
    id: shell

    Switcher {
        id: sw
        // The fake Hyprland can answer slowly on a busy machine: no falling back to the focused
        // monitor (DP-9) before it does, or "the monitor under the pointer" is not what is tested.
        pointerMs: 10000
    }

    TestCase {
        id: input
        name: "switcher-windows"
        when: false
    }

    // Real-shaped window titles (tests/fixtures/real/window-titles.json): the extra windows
    // carry them, so the cells meet long, right-to-left, CJK, emoji and empty titles.
    FileView {
        id: realTitles
        path: Quickshell.env("DRIFT_FIXTURES") + "/window-titles.json"
        blockLoading: true
    }
    FileView {
        id: requests
        path: Quickshell.env("DRIFT_TEST_HYPR") + "/requests.log"
        blockAllReads: true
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

    FileView {
        id: data
        path: Quickshell.env("DRIFT_TEST_HYPR") + "/data.json"
        blockAllReads: true
        // Written before the next request reaches the fake, which reads the file per request.
        blockWrites: true
        printErrors: false
    }

    TestRun {
        id: run
        // Each step waits for its condition; past this it runs anyway, so its checks fail.
        patience: 8000
    }

    Item {
        id: t
        function check(name, ok, info) {
            run.check(name, ok, info);
        }

        function wins() {
            return StandIns.windows.filter(w => w.visible);
        }
        function windowsOn() {
            return wins().map(w => w.modelData?.name).join(",");
        }
        // The switcher's own window on a monitor (nothing on the others).
        function win(name) {
            return StandIns.windows.find(w => w.modelData?.name === name && w.cols !== undefined) ?? null;
        }
        function focused() {
            requests.reload();
            return requests.text().split("\n").filter(l => l.indexOf("hl.dsp.focus") >= 0).map(l => (l.match(/address:(0x\w+)/) ?? [])[1]);
        }
        function setData(change) {
            data.reload();
            const d = JSON.parse(data.text());
            change(d);
            data.setText(JSON.stringify(d));
        }
        function titles() {
            return sw.windows.map(w => w.title).join(",");
        }
        function up(what, name) {
            const w = win(name);
            t.check(what + ": shown on " + name, sw.shown && sw.screenName === name, sw.screenName);
            t.check(what + ": its panel on " + name + ", no window on the others", w?.cols !== undefined && windowsOn() === name, windowsOn());
            t.check(what + ": the keyboard on " + name, w?.qw.active === true && w.qw.activeFocusItem !== null, w?.qw.activeFocusItem);
        }
        function picked() {
            return sw.windows[sw.sel]?.title ?? "";
        }
        // The first item under the switcher's window on a monitor for which test(item) holds.
        function findIn(item, test) {
            if (!item)
                return null;
            if (test(item))
                return item;
            for (const c of item.children) {
                const f = findIn(c, test);
                if (f)
                    return f;
            }
            return null;
        }
        function cell(name, i) {
            return findIn(win(name)?.contentItem, o => o.tl !== undefined && o.index === i);
        }
        function panelOf(name) {
            return findIn(win(name)?.contentItem, o => o.pad !== undefined && o.width > 0);
        }
        function viewOf(name) {
            return findIn(win(name)?.contentItem, o => o.contentY !== undefined && o.interactive !== undefined);
        }
        // The pointer onto the middle of a cell, moved by dx (window coordinates).
        // A resting pointer keeps its window coordinates while the panel animates in under it.
        property var rest: null
        function pickInView() {
            const v = viewOf("DP-4"), c = cell("DP-4", sw.sel);
            const top = c && v ? c.mapToItem(v, 0, 0).y : -1;
            return !!c && v.contentY > 0 && top >= 0 && top + c.height <= v.height;
        }
        function pointTo(name, i, dx) {
            const c = cell(name, i);
            const p = c.mapToItem(null, c.width / 2 + dx, c.height / 2);
            rest = p;
            input.mouseMove(win(name).contentItem, p.x, p.y);
        }
        function stayAt(name) {
            input.mouseMove(win(name).contentItem, rest.x, rest.y);
        }
        function realTitle(i) {
            const all = JSON.parse(realTitles.text());
            return all[i % all.length];
        }
        function addWindows(d, n, monitor, ws) {
            const from = d.clients.length;
            for (let j = 0; j < n; j++) {
                const i = from + j;
                d.clients.push({ address: "0xb" + i, mapped: true, hidden: false, monitor: monitor, workspace: { id: ws, name: String(ws) }, class: "app" + i, title: t.realTitle(i), pid: 0, size: [1200, 800], at: [0, 0], focusHistoryID: 10 + i });
            }
        }
        // The cell of a window by address, a leaving one too.
        function cellOf(name, address) {
            return findIn(win(name)?.contentItem, o => o.tl !== undefined && o.key === address);
        }
        function closedClean() {
            return !sw.mapped && !sw.grab && windowsOn() === "";
        }

        property int before: 0

        Component.onCompleted: run.steps([
            // Hyprland's monitors in Quickshell
            [() => Quickshell.screens.length === 3, () => sw.atPointer(name => sw.step(name, 1))],
            // the panel after the hold
            [() => sw.shown && win("DP-9")?.qw.active, () => {
                    up("Alt+Tab held", "DP-9");
                    t.check("this monitor's windows, most recent first", t.titles() === "Editor,Browser,Terminal,Files", t.titles());
                    t.check("one step: the window before", t.picked() === "Browser", t.picked());
                    input.keyClick(Qt.Key_Tab);
                    t.check("Tab: the next one", t.picked() === "Terminal", t.picked());
                    input.keyClick(Qt.Key_Backtab, Qt.ShiftModifier);
                    t.check("Shift+Tab: back", t.picked() === "Browser", t.picked());
                    input.keyClick(Qt.Key_Right);
                    input.keyClick(Qt.Key_Down);
                    t.check("Right, Down: on", t.picked() === "Files", t.picked());
                    input.keyClick(Qt.Key_Tab);
                    t.check("Tab past the last: the first", t.picked() === "Editor", t.picked());
                    input.keyClick(Qt.Key_Left);
                    input.keyClick(Qt.Key_Up);
                    t.check("Left, Up: back, around the start", t.picked() === "Terminal", t.picked());
                    // The rest of STANDARDS → Behaviour's key table.
                    input.keyClick(Qt.Key_End);
                    t.check("End: the last", t.picked() === "Files", t.picked());
                    input.keyClick(Qt.Key_Home);
                    t.check("Home: the first", t.picked() === "Editor", t.picked());
                    input.keyClick(Qt.Key_PageDown);
                    t.check("Page Down: a row on, at most to the last", sw.sel > 0, t.picked());
                    input.keyClick(Qt.Key_PageUp);
                    t.check("Page Up: a row back", t.picked() === "Editor", t.picked());
                    input.keyClick(Qt.Key_Tab);
                    input.keyClick(Qt.Key_Tab);
                    input.keyClick(Qt.Key_Return);
                    t.check("Enter: the panel leaves", !sw.shown);
                }],
            // Enter: focus sent
            [() => t.focused().length === 1 && t.closedClean(), () => {
                    t.check("Enter focuses the pick", t.focused()[0] === "0xa4", t.focused());
                    t.before = t.focused().length;
                    sw.step("DP-9", 1);
                }],
            // the panel again
            [() => sw.shown && win("DP-9")?.qw.active, () => {
                    up("again", "DP-9");
                    input.keyClick(Qt.Key_Escape);
                    t.check("Escape: the panel leaves", !sw.shown);
                }],
            // Escape: gone
            [() => t.closedClean(), () => {
                    t.check("Escape switches nothing", t.focused().length === t.before, t.focused());
                    sw.step("DP-9", 1);
                }],
            // the panel under a resting pointer
            [() => sw.shown && win("DP-9")?.qw.active && t.cell("DP-9", 0), () => {
                    // The hover a window gets when it appears under the pointer: no move yet.
                    t.pointTo("DP-9", 0, 0);
                    t.check("a resting pointer keeps the pick", t.picked() === "Browser", t.picked());
                    input.keyClick(Qt.Key_Tab);
                    t.stayAt("DP-9");
                    t.check("the pointer still: Tab's pick stays", t.picked() === "Terminal", t.picked());
                    input.keyClick(Qt.Key_Return);
                }],
            // the resting pointer's Enter
            [() => t.focused().length === t.before + 1 && t.closedClean(), () => {
                    t.check("Enter under a resting pointer focuses Tab's pick", t.focused()[t.before] === "0xa4", t.focused());
                    t.before = t.focused().length;
                    sw.step("DP-9", 1);
                }],
            // the panel for a click
            [() => sw.shown && win("DP-9")?.qw.active && t.cell("DP-9", 0), () => {
                    t.pointTo("DP-9", 0, 0);
                    t.pointTo("DP-9", 0, 6);
                    t.check("a pointer that moves picks the window under it", t.picked() === "Editor", t.picked());
                    input.mouseClick(t.win("DP-9").contentItem, 5, 5);
                    t.check("a click outside the panel: it leaves", !sw.shown);
                }],
            // the click: gone
            [() => t.closedClean(), () => {
                    t.check("a click outside switches nothing", t.focused().length === t.before, t.focused());
                    sw.step("DP-9", 1);
                }],
            // Hyprland hands the window holding the keyboard a press on another monitor, at a point
            // outside it: here one left of DP-9's window, on DP-4.
            // the panel on DP-9, nothing on the others
            [() => sw.shown && win("DP-9")?.qw.active, () => {
                    t.check("no window on the other monitors", t.windowsOn() === "DP-9", t.windowsOn());
                    input.mouseClick(t.win("DP-9").contentItem, -40, 40);
                    t.check("a click on another monitor: it leaves", !sw.shown);
                }],
            // the other monitor's click: gone
            [() => t.closedClean(), () => {
                    t.check("a click on another monitor switches nothing", t.focused().length === t.before, t.focused());
                    // A quick Alt+Tab: Alt goes up before the hold time.
                    sw.step("DP-9", 1);
                }],
            // the list read
            [() => sw.armed, () => {
                    sw.commit();
                    t.check("a quick tap never shows the panel", !sw.shown && !sw.mapped);
                }],
            // the tap's focus
            [() => t.focused().length === t.before + 1 && t.closedClean(), () => {
                    t.check("a quick tap focuses the window before", t.focused()[t.before] === "0xa2", t.focused());
                    // The pointer moves to the left monitor, which has two windows.
                    t.setData(d => {
                        d.cursorpos = { x: 100, y: 500 };
                        d.clients.push({ address: "0xa6", mapped: true, hidden: false, monitor: 0, workspace: { id: 1, name: "1" }, class: "notes", title: "Notes", pid: 0, size: [1200, 800], at: [0, 0], focusHistoryID: 5 });
                    });
                    sw.atPointer(name => sw.step(name, 1));
                }],
            // the panel on the left monitor
            [() => sw.shown && win("DP-4")?.qw.active, () => {
                    up("the pointer on the left monitor", "DP-4");
                    t.check("that monitor's windows", t.titles() === "Chat,Notes", t.titles());
                    t.check("one step: Notes picked", t.picked() === "Notes", t.picked());
                    // The list was read once; a window that closed kept its card and the pick.
                    t.setData(d => d.clients = d.clients.filter(c => c.address !== "0xa6"));
                    events.send(["closewindow>>a6"]);
                }],
            // the picked window closed while the panel is up
            [() => t.titles() === "Chat" && !t.cellOf("DP-4", "0xa6"), () => {
                    t.check("a window that closes loses its card", t.titles() === "Chat" && !t.cellOf("DP-4", "0xa6"), t.titles());
                    t.check("its pick moves to the neighbour", sw.shown && t.picked() === "Chat", t.picked());
                    t.setData(d => d.clients.push({ address: "0xa6", mapped: true, hidden: false, monitor: 0, workspace: { id: 1, name: "1" }, class: "notes", title: "Notes", pid: 0, size: [1200, 800], at: [0, 0], focusHistoryID: 5 }));
                    events.send(["openwindow>>a6,1,notes,Notes"]);
                }],
            // a window that opens while the panel is up
            [() => t.titles() === "Chat,Notes" && t.cellOf("DP-4", "0xa6"), () => {
                    t.check("a window that opens gets a card", t.titles() === "Chat,Notes" && !!t.cellOf("DP-4", "0xa6"), t.titles());
                    t.check("the pick stays on its window", t.picked() === "Chat", t.picked());
                    input.keyClick(Qt.Key_Escape);
                }],
            // gone again
            [() => t.closedClean() && Date.now() - sw.lastToggle > sw.debounceMs, () => {
                    t.check("nothing left behind", t.windowsOn() === "", t.windowsOn());
                    t.setData(d => t.addWindows(d, 28, 0, 1));
                    sw.atPointer(name => sw.step(name, 1));
                }],
            // the panel with 30 windows
            [() => sw.shown && win("DP-4")?.qw.active && sw.windows.length === 30 && t.cell("DP-4", 29), () => {
                    const w = t.win("DP-4"), p = t.panelOf("DP-4");
                    t.check("30 windows: the panel fits the screen", p.y >= 0 && p.y + p.height <= w.height && p.x >= 0 && p.x + p.width <= w.width, [p.x, p.y, p.width, p.height, w.width, w.height].join());
                    t.check("30 windows: smaller previews, no scrolling", !w.fit.scroll && w.fit.rows * w.fit.cols >= 30, JSON.stringify(w.fit));
                    input.keyClick(Qt.Key_Escape);
                }],
            // 30 windows: gone
            [() => t.closedClean() && Date.now() - sw.lastToggle > sw.debounceMs, () => {
                    t.setData(d => t.addWindows(d, 120, 0, 1));
                    sw.atPointer(name => sw.step(name, 1));
                }],
            // the panel with 150 windows
            [() => sw.shown && win("DP-4")?.qw.active && sw.windows.length === 150 && t.viewOf("DP-4"), () => {
                    const w = t.win("DP-4"), p = t.panelOf("DP-4"), v = t.viewOf("DP-4");
                    t.check("150 windows: the panel still fits", p.y >= 0 && p.y + p.height <= w.height, [p.y, p.height, w.height].join());
                    t.check("150 windows: the smallest previews scroll", w.fit.scroll && w.fit.ph === 60, JSON.stringify(w.fit));
                    // The keys are checked above; this is about the view following the pick.
                    sw.sel = sw.windows.length - 1;
                }],
            // the view glides to the pick with the move token (DriftScrollBar.glideTo)
            [() => t.pickInView(), () => {
                    const v = t.viewOf("DP-4"), c = t.cell("DP-4", sw.sel), top = c.mapToItem(v, 0, 0).y;
                    t.check("the pick past the last row is scrolled into view", v.contentY > 0 && top >= 0 && top + c.height <= v.height, [sw.sel, v.contentY, top, c.height, v.height].join());
                    sw.close("Escape");
                }],
            // the last: gone
            [() => t.closedClean(), () => t.check("nothing left behind", t.windowsOn() === "", t.windowsOn())]
        ])
    }
}
