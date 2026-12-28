import QtQuick
import QtTest
import Quickshell
import Quickshell.Io
import "kit/qs"
import "standins.js" as StandIns

// Headless test of the launcher on three monitors with real keys and clicks: a Super tap
// opens the search on the monitor under the pointer, typing finds an app, Down/Up and Tab move the
// selection, Enter starts it (through systemd-run and gtk-launch; a stub systemd-run logs it in calls.log) after a jump to an empty
// workspace, Escape, a toggle and a click on another monitor close it and start nothing. `drift test`
// runs it offscreen with three screens named like a laptop's (DP-4, DP-9, DP-6),
// surfaces/launcher next to it with its windows as StandInPanel, two test apps and a stand-in
// Hyprland (tests/qml/fake_hypr.py, data in bin/drift_lib/testing.py LAUNCHER_HYPR).
ShellRoot {
    id: shell

    Launcher {
        id: l
        // The fake Hyprland can answer slowly on a busy machine: no falling back to the focused
        // monitor (DP-9) before it does, or "the monitor under the pointer" is not what is tested.
        pointerMs: 10000
    }

    // Every opening of the search: does the result list of the last one still show?
    Connections {
        id: openings
        target: l
        property int count: 0
        property var leftover: []
        function onOpened() {
            if (l.mode !== "search")
                return;
            Qt.callLater(() => {
                openings.count++;
                const list = t.resultList(l.screenName);
                if (list?.visible)
                    openings.leftover.push(list.shownItems.map(i => i.title).join(","));
            });
        }
    }

    // Every value the pull flight's progress takes.
    Connections {
        id: flight
        target: null
        property real most: 0
        function onFChanged() {
            most = Math.max(most, target.f);
        }
    }

    TestCase {
        id: input
        name: "launcher-windows"
        when: false
    }

    FileView {
        id: requests
        path: Quickshell.env("DRIFT_TEST_HYPR") + "/requests.log"
        blockAllReads: true
        printErrors: false
    }

    FileView {
        id: data
        path: Quickshell.env("DRIFT_TEST_HYPR") + "/data.json"
        blockAllReads: true
        blockWrites: true
        printErrors: false
    }

    // Hyprland's events, sent by the stand-in as written here (tests/qml/fake_hypr.py).
    FileView {
        id: events
        path: Quickshell.env("DRIFT_TEST_HYPR") + "/events"
        blockWrites: true
        printErrors: false
        property string sent: ""
        function send(lines) {
            sent += lines.map(x => x + "\n").join("");
            setText(sent);
        }
    }

    FileView {
        id: calls
        path: Quickshell.env("HOME") + "/calls.log"
        blockAllReads: true
        printErrors: false
    }

    TestRun {
        id: run
        // Each step waits for its condition; past this it runs anyway, so its checks fail.
        patience: 8000
    }

    Item {
        id: t
        property var before: null
        function check(name, ok, info) {
            run.check(name, ok, info);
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
        function wins() {
            return StandIns.windows.filter(w => w.visible);
        }
        function windowsOn() {
            return wins().map(w => w.modelData?.name).join(",");
        }
        function win(name) {
            return StandIns.windows.find(w => w.modelData?.name === name) ?? null;
        }
        function launched() {
            calls.reload();
            return calls.text().split("\n").filter(x => x.indexOf("systemd-run") === 0 && x.indexOf("--version") < 0 && x.indexOf("gtk-launch drift-test-") >= 0);
        }
        // Starts of the test app's own action: its command, not gtk-launch.
        function actions() {
            calls.reload();
            return calls.text().split("\n").filter(x => x.indexOf("systemd-run") === 0 && x.indexOf("-- drift-test-app alpha --private") >= 0);
        }
        function settings() {
            calls.reload();
            return calls.text().split("\n").filter(x => x.indexOf("systemd-run") === 0 && x.indexOf("drift-test-bin settings") >= 0);
        }
        // Web addresses opened.
        function searches() {
            calls.reload();
            return calls.text().split("\n").filter(x => x.indexOf("systemd-run") === 0 && x.indexOf("xdg-open") >= 0);
        }
        // How often the launcher asked the fake Hyprland where the pointer is.
        function cursorAsks() {
            requests.reload();
            return requests.text().split("\n").filter(x => x.indexOf("cursorpos") >= 0).length;
        }
        function jumps() {
            requests.reload();
            return requests.text().split("\n").filter(x => x.indexOf("drift.launch_workspace") >= 0);
        }
        function type(text) {
            for (const ch of text)
                input.keyClick(ch);
        }
        function up(what, name) {
            const w = win(name);
            t.check(what + ": shown on " + name, l.shown && l.screenName === name && w?.main === true, l.screenName);
            t.check(what + ": a window on " + name + " only", windowsOn() === name, windowsOn());
            t.check(what + ": the keyboard on " + name, w?.qw.active === true && w.qw.activeFocusItem !== null, w?.qw.activeFocusItem);
        }
        // The addresses of Landing's side cards on DP-6.
        function sideCards() {
            return findAll(win("DP-6")?.contentItem, o => o.side !== undefined && o.col !== undefined && o.modelData?.address !== undefined, []).map(o => o.modelData.address);
        }
        function closedClean() {
            return !l.mapped && windowsOn() === "";
        }
        // Hyprland's answer changed: `edit` gets the parsed data.json and changes it.
        function hypr(edit) {
            const d = JSON.parse(data.text());
            edit(d);
            data.setText(JSON.stringify(d));
        }
        property int asksAtMark: 0
        property int rowsBefore: 0
        property string gapsRow: ""
        // The result list in a monitor's window (ResultList.qml).
        function resultList(name = "DP-9") {
            const walk = it => {
                for (const c of it?.children ?? []) {
                    if (c.heldRows !== undefined)
                        return c;
                    const f = walk(c);
                    if (f)
                        return f;
                }
                return null;
            };
            return walk(t.win(name)?.contentItem);
        }
        function names() {
            return l.items.map(i => i.name ?? i.title ?? "").join(",");
        }

        Component.onCompleted: run.steps([
            // the screens
            [() => Quickshell.screens.length === 3, () => l.atPointer(name => l.tapOn(name))],
            // the search on the pointer's monitor
            [() => l.shown && t.win("DP-9")?.qw.active, () => {
                    up("Super tap", "DP-9");
                    // A key of one's own on Settings → Launcher.
                    DriftSettings.set("driftLauncher", "webKeys", [{ key: "yt", name: "My Videos", url: "https://video.example/?q=%s" }]);
                    t.type("yt cats");
                }],
            [() => l.q === "yt cats" && l.items[0]?.title.includes("My Videos"), () => {
                    t.check("an own web search key wins over the built-in one", l.items.length === 1 && l.items[0].title === "Search My Videos for “cats”", t.names());
                    l.items[0].run();
                }],
            [() => t.searches().length > 0, () => {
                    t.check("… and opens its address", t.searches().length === 1 && t.searches()[0].endsWith("xdg-open https://video.example/?q=cats"), t.searches());
                    for (let i = 0; i < 7; i++)
                        input.keyClick(Qt.Key_Backspace);
                    t.type("drift test");
                }],
            // the query
            [() => l.q === "drift test" && l.items.length >= 2, () => {
                    t.check("typing finds both test apps", t.names().indexOf("Drift Test Alpha") >= 0 && t.names().indexOf("Drift Test Beta") >= 0, t.names());
                    t.check("the first result is selected", l.selected === 0, l.selected);
                    // The selected row's icon, grown to its full zoom, keeps clear of the selection bar.
                    const all = [], walk = it => { for (const c of it.children ?? []) { all.push(c); walk(c); } };
                    walk(t.win("DP-9").contentItem);
                    const bar = all.find(c => c.objectName === "selectionBar" && c.height > 0 && c.visible);
                    const icon = bar ? all.find(c => c.objectName === "resultIcon" && c.parent?.parent === bar.parent) : null;
                    const gap = icon ? icon.mapToItem(bar.parent, 0, 0).x + icon.width / 2 * (1 - Config.rowZoom) - (bar.x + bar.width) : -1;
                    t.check("the selected icon stays clear of the selection bar", !!icon && gap >= 6, gap);
                    // Picked reads as in every ListRow: the title in DemiBold, the others Medium.
                    const rows = all.filter(c => c.textItem !== undefined && c.descriptionItem !== undefined && c.selected !== undefined && c.visible);
                    t.check("the picked row's title is DemiBold, the others Medium", rows.length >= 2 && rows.every(r => r.textItem.font.weight === (r.selected ? Font.DemiBold : Font.Medium)), rows.map(r => r.selected + ":" + r.textItem.font.weight));
                    input.keyClick(Qt.Key_Down);
                    t.check("Down: the next one", l.selected === 1, l.selected);
                    input.keyClick(Qt.Key_Up);
                    t.check("Up: back", l.selected === 0, l.selected);
                    input.keyClick(Qt.Key_Tab);
                    t.check("Tab: the next one", l.selected === 1, l.selected);
                    input.keyClick(Qt.Key_Backtab, Qt.ShiftModifier);
                    t.check("Shift+Tab: back", l.selected === 0, l.selected);
                    // The rest of STANDARDS → Behaviour's key table.
                    const n = l.items.length;
                    input.keyClick(Qt.Key_Up);
                    t.check("Up on the first: round to the last", l.selected === n - 1, l.selected);
                    input.keyClick(Qt.Key_Home);
                    t.check("Home: the first", l.selected === 0, l.selected);
                    input.keyClick(Qt.Key_End);
                    t.check("End: the last", l.selected === n - 1, l.selected);
                    input.keyClick(Qt.Key_PageUp);
                    t.check("Page Up: six back", l.selected === Math.max(0, n - 7), l.selected);
                    input.keyClick(Qt.Key_PageDown);
                    t.check("Page Down: six on", l.selected === Math.min(n - 1, Math.max(0, n - 7) + 6), l.selected);
                    input.keyClick(Qt.Key_Home);
                    const sections = l.items.map(i => i.section).filter((x, i, a) => i === 0 || x !== a[i - 1]);
                    t.check("more than one section to switch between", sections.length > 1, sections.join(","));
                    input.keyClick(Qt.Key_Tab, Qt.ControlModifier);
                    t.check("Ctrl+Tab: the first row of the next section", l.items[l.selected]?.section === sections[1] && l.items[l.selected - 1]?.section === sections[0], l.selected + " " + sections.join(","));
                    input.keyClick(Qt.Key_Backtab, Qt.ControlModifier | Qt.ShiftModifier);
                    t.check("Ctrl+Shift+Tab: back to the first section", l.selected === 0, l.selected);
                    t.before = t.names().split(",")[0];
                    input.keyClick(Qt.Key_Return);
                    t.check("Enter: the launcher leaves", !l.shown);
                }],
            // Enter: started
            [() => t.launched().length === 1 && t.closedClean() && Date.now() - l.lastToggle > l.debounceMs, () => {
                    const app = t.before === "Drift Test Alpha" ? "alpha" : "beta";
                    t.check("Enter starts the selected app", t.launched()[0].indexOf("gtk-launch drift-test-" + app) >= 0, t.launched());
                    t.check("… on an empty workspace of that monitor", t.jumps().length === 1 && t.jumps()[0].indexOf("DP-9") >= 0, t.jumps());
                    l.tapOn("DP-9");
                }],
            // the search for an action
            [() => l.shown && t.win("DP-9")?.qw.active, () => t.type("private")],
            // the action found by its name
            [() => l.q === "private" && t.names().indexOf("New Private Window") >= 0, () => {
                    l.selected = l.items.findIndex(i => i.title === "New Private Window");
                    t.check("the action's row names its app", l.items[l.selected].sub === "Drift Test Alpha", l.items[l.selected].sub);
                    input.keyClick(Qt.Key_Return);
                    t.check("Enter on an action: the launcher leaves", !l.shown);
                }],
            // the action started
            [() => t.actions().length === 1 && t.closedClean() && Date.now() - l.lastToggle > l.debounceMs, () => {
                    t.check("an action is started with its own command, in its app's scope", (t.actions()[0] ?? "").indexOf("app-drift-drift_test_alpha-") >= 0, t.actions());
                    l.tapOn("DP-9");
                }],
            // the search for the app
            [() => l.shown && t.win("DP-9")?.qw.active, () => t.type("drift test alpha")],
            // the app with an action
            [() => l.q === "drift test alpha" && l.items[0]?.entry, () => {
                    t.check("the app row has more", l.items[0].more === true && t.names().indexOf("New Private Window") < 0, t.names());
                    input.keyClick(Qt.Key_Right);
                    t.check("Right: the app's own actions", l.sub !== null && t.names() === "New Private Window", t.names());
                    input.keyClick(Qt.Key_Left);
                    t.check("Left: back to the results", l.sub === null && l.items[l.selected]?.title === "Drift Test Alpha", t.names());
                    input.keyClick(Qt.Key_Right);
                    input.keyClick(Qt.Key_Escape);
                    t.check("Escape in the actions: back, still open", l.sub === null && l.shown, l.shown);
                    input.keyClick(Qt.Key_Right);
                    input.keyClick(Qt.Key_Return);
                    t.check("Enter in the actions: the launcher leaves", !l.shown);
                }],
            // the action started with Right
            [() => t.actions().length === 2 && t.closedClean() && Date.now() - l.lastToggle > l.debounceMs, () => {
                    t.check("nothing else started", t.launched().length === 1, t.launched());
                    l.tapOn("DP-9");
                }],
            // A settings page starts `drift settings <page>` through Paths.tool: $DRIFT_BIN here.
            // the search for a settings page
            [() => l.shown && t.win("DP-9")?.qw.active, () => t.type("night light")],
            // the settings page found
            [() => l.q === "night light" && l.items.some(i => i.rec?.kind === "setting"), () => {
                    l.selected = l.items.findIndex(i => i.rec?.kind === "setting");
                    input.keyClick(Qt.Key_Return);
                    t.check("Enter on a settings page: the launcher leaves", !l.shown);
                }],
            // the settings page started
            [() => t.settings().length === 1 && t.closedClean() && Date.now() - l.lastToggle > l.debounceMs, () => {
                    t.check("a settings page runs $DRIFT_BIN settings <page>", t.settings()[0].indexOf("-- drift-test-bin settings driftNightLight") >= 0, t.settings());
                    l.tapOn("DP-9");
                }],
            // A row on a settings page: the settings app's own index, the row as the second line.
            [() => l.shown && t.win("DP-9")?.qw.active, () => t.type("gaps")],
            [() => l.q === "gaps" && l.items.some(i => i.rec?.kind === "setting" && i.rec.words), () => {
                    const at = l.items.findIndex(i => i.rec?.kind === "setting" && i.rec.words);
                    const it = l.items[at];
                    t.check("\"gaps\" offers a row of Windows, the row as its second line", it.title === "Windows" && it.sub === it.rec.words && /gaps/i.test(it.sub), it.title + " / " + it.sub);
                    t.gapsRow = it.sub;
                    l.selected = at;
                    input.keyClick(Qt.Key_Return);
                }],
            [() => t.settings().length === 2 && t.closedClean() && Date.now() - l.lastToggle > l.debounceMs, () => {
                    t.check("a row runs $DRIFT_BIN settings <page> <row>", t.settings()[1].indexOf("-- drift-test-bin settings driftHypr " + t.gapsRow) >= 0, t.settings());
                    l.tapOn("DP-9");
                }],
            // the search again
            [() => l.shown && t.win("DP-9")?.qw.active, () => t.type("alpha")],
            // The results fade with the rows they had, not empty.
            // the rows for alpha
            [() => l.q === "alpha" && l.items.length > 0 && t.resultList()?.rows.count === l.items.length, () => {
                    for (let i = 0; i < 4; i++)
                        input.keyClick(Qt.Key_Backspace);
                }],
            // the rows for a
            [() => l.q === "a" && l.items.length > 0 && t.resultList().rows.count === l.items.length, () => {
                    t.rowsBefore = t.resultList().rows.count;
                    input.keyClick(Qt.Key_Backspace);
                    t.check("the query cleared: the list leaves with its rows", l.items.length === 0 && t.resultList().rows.count === t.rowsBefore, t.resultList().rows.count + " of " + t.rowsBefore);
                }],
            // the list gone
            [() => !t.resultList().visible, () => {
                    t.check("… the same rows until it is gone", t.resultList().rows.count === t.rowsBefore, t.resultList().rows.count + " of " + t.rowsBefore);
                    input.keyClick(Qt.Key_Escape);
                    t.check("Escape: it leaves", !l.shown);
                }],
            // Escape: gone
            [() => t.closedClean() && Date.now() - l.lastToggle > l.debounceMs, () => {
                    t.check("Escape starts nothing", t.launched().length === 1, t.launched());
                    l.tapOn("DP-4");
                }],
            // the search on the left monitor
            [() => l.shown && t.win("DP-4")?.qw.active, () => {
                    up("a tap on the left monitor", "DP-4");
                    t.check("a new search is empty", l.query === "", l.query);
                    // Hyprland hands the window holding the keyboard a press on another monitor, at
                    // a point outside it: here one right of DP-4's window, on DP-9.
                    input.mouseClick(t.win("DP-4").contentItem, t.win("DP-4").width + 40, 40);
                    t.check("a click on another monitor: it leaves", !l.shown);
                }],
            // the click: gone
            [() => t.closedClean() && Date.now() - l.lastToggle > l.debounceMs, () => {
                    t.check("the click starts nothing", t.launched().length === 1, t.launched());
                    l.tapOn("DP-9");
                }],
            // A second tap after the debounce (a press and its release within it are one tap).
            // open for the toggle
            [() => l.shown && t.win("DP-9")?.qw.active && Date.now() - l.lastToggle > l.debounceMs, () => l.tapOn("DP-9")],
            // a second tap: gone
            [() => t.closedClean(), () => {
                    t.check("nothing started, nothing left", t.launched().length === 1 && t.windowsOn() === "", t.windowsOn());
                    t.check("the search opens without the last one's rows", openings.count >= 8 && openings.leftover.length === 0, openings.count + ": " + openings.leftover.join(" | "));
                }],
            // After the launcher's own jump to an empty workspace Landing stays away for a moment.
            // Landing allowed again
            [() => Date.now() > l.landing.suppressUntil, () => {
                    // Landing by the pointer. DP-6's workspace empties, the pointer enters it.
                    t.hypr(d => {
                        d.clients = d.clients.filter(c => c.address !== "0xa7");
                        d.cursorpos = { x: 2 * 2560 + 500, y: 500 };
                        d.layers = {};
                    });
                    events.send(["focusedmon>>DP-6,21", "focusedmonv2>>DP-6,21"]);
                }],
            // Landing by the pointer on DP-6
            [() => l.shown && l.mode === "landing" && l.screenName === "DP-6", () => {
                    // A pulled card's flight takes the motion style's curve: Pop (the default)
                    // overshoots, the old fixed OutCubic never did.
                    const w = t.win("DP-6").contentItem;
                    flight.target = t.findAll(w, o => o.f !== undefined && o.u !== undefined && o.area !== undefined, [])[0] ?? null;
                    const card = Qt.createQmlObject("import QtQuick; Rectangle { width: 320; height: 200 }", w);
                    l.pullCard(card, null);
                }],
            [() => flight.target && flight.target.u === 1, () => {
                    t.check("the pull flight follows the motion style (Pop overshoots)", flight.most > 1 && flight.target.f === 1, flight.most);
                    // An app on a side screen quits by itself (its tray menu): only closewindow
                    // comes, no focus or workspace change. Another window stays on that workspace.
                    t.check("Landing shows a side card for each window on the other screens", t.sideCards().includes("0xa1") && t.sideCards().includes("0xa2"), t.sideCards());
                    t.hypr(d => d.clients = d.clients.filter(c => c.address !== "0xa2"));
                    events.send(["closewindow>>a2"]);
                }],
            // its card gone
            [() => !t.sideCards().includes("0xa2"), () => {
                    t.check("a window closing on a side screen takes its card away", !t.sideCards().includes("0xa2"), t.sideCards());
                    t.check("… the other cards and Landing stay", t.sideCards().includes("0xa1") && l.shown && l.mode === "landing" && l.screenName === "DP-6", t.sideCards() + " " + l.screenName);
                    // A popout that closes hands the keyboard to a window on DP-9: Hyprland says
                    // DP-9 is focused while the pointer stays on DP-6.
                    t.asksAtMark = t.cursorAsks();
                    events.send(["focusedmon>>DP-9,11", "focusedmonv2>>DP-9,11"]);
                }],
            // The focus change looked at: the launcher asked where the pointer is (Landing leaves only
            // if it is elsewhere), and once more after the dwell, so the first answer is in.
            [() => l.landing.pointerOn === "DP-9" && t.cursorAsks() >= t.asksAtMark + 2, () => {
                    t.check("the keyboard going to another monitor leaves Landing up while the pointer stays", l.shown && l.mode === "landing" && l.screenName === "DP-6", l.shown + " " + l.screenName);
                    t.hypr(d => d.cursorpos = { x: 2560 + 500, y: 500 });
                    events.send(["focusedmon>>DP-4,1", "focusedmonv2>>DP-4,1"]);
                }],
            // the pointer really left: Landing goes
            [() => !l.shown, () => t.check("Landing by the pointer closes once the pointer is on another monitor", !l.shown)],
            // gone
            [() => t.closedClean(), () => {}]
        ])
    }
}
