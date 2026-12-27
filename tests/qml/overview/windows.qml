import QtQuick
import QtTest
import Quickshell
import Quickshell.Io
import "standins.js" as StandIns

// Headless test of the workspace overview on three monitors with real keys and pointer moves
//: Super+Tab opens it with the keyboard on that monitor and the active workspace picked,
// the keys move the pick, the pointer picks once it moved, one card on the main monitor carries the
// ring, Enter goes to the picked workspace, Escape and a click outside go nowhere, a second
// Super+Tab closes it. `drift test` runs it offscreen with three screens named like the work
// laptop's (DP-4, DP-9, DP-6), surfaces/overview next to it with its windows as StandInPanel, and
// a stand-in Hyprland (tests/qml/fake_hypr.py, data in bin/drift_lib/testing.py SWITCHER_HYPR)
// that logs each dispatch. Default settings: on every monitor.
ShellRoot {
    id: shell

    Overview {
        id: ov
    }

    TestCase {
        id: input
        name: "overview-windows"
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
        // Written before the next request reaches the fake, which reads the file per request.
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

        function check(name, ok, info) {
            run.check(name, ok, info);
        }

        function win(name) {
            return StandIns.windows.find(w => w.modelData?.name === name && w.cardW !== undefined) ?? null;
        }
        function windowsOn() {
            return StandIns.windows.filter(w => w.visible).map(w => w.modelData?.name).sort().join(",");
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
        // A monitor's workspace cards, in their order; one leaving is no longer one of them.
        function cards(name) {
            return findAll(win(name)?.contentItem, o => o.picked !== undefined && o.zoom !== undefined && o.isActive !== undefined && !o.leaving, []).sort((a, b) => a.index - b.index);
        }
        function picked(name) {
            return cards(name).filter(c => c.picked).map(c => c.modelData.id).join(",");
        }
        function workspaceDispatches() {
            requests.reload();
            return requests.text().split("\n").filter(l => l.indexOf("hl.dsp.focus") >= 0).map(l => (l.match(/workspace = "(\d+)"/) ?? [])[1]).filter(Boolean);
        }
        // The pointer onto the middle of a card (two moves: the pointer picks only once it moved).
        function pointTo(name, i) {
            const c = cards(name)[i];
            const p = c.mapToItem(null, c.width / 2, c.height / 2);
            input.mouseMove(win(name).contentItem, p.x - 5, p.y);
            input.mouseMove(win(name).contentItem, p.x, p.y);
        }
        function setData(change) {
            data.reload();
            const d = JSON.parse(data.text());
            change(d);
            data.setText(JSON.stringify(d));
        }
        function closedClean() {
            return !ov.mapped && windowsOn() === "";
        }
        function open() {
            ov.lastToggle = 0;
            ov.toggleAt("DP-9");
        }
        function up(what) {
            t.check(what + ": opened on DP-9", ov.shown && ov.screenName === "DP-9", ov.screenName);
            t.check(what + ": a window on every monitor (setting: all)", windowsOn() === "DP-4,DP-6,DP-9", windowsOn());
            t.check(what + ": the keyboard on DP-9", win("DP-9")?.qw.active === true && win("DP-9").qw.activeFocusItem !== null, win("DP-9")?.qw.activeFocusItem);
        }

        property int dispatched: 0
        property string orig: ""
        property int reqs: 0

        // The window previews of a card, and the dispatches since mark().
        function thumbs(name, i) {
            return findAll(cards(name)[i], o => o.keyed !== undefined && o.modelData?.address !== undefined && !o.leaving, []);
        }
        function thumb(name, address) {
            return findAll(win(name)?.contentItem, o => o.keyed !== undefined && o.modelData?.address === address && !o.leaving, [])[0] ?? null;
        }
        // A preview still there while it plays out.
        function leavingThumb(name, address) {
            return findAll(win(name)?.contentItem, o => o.keyed !== undefined && o.modelData?.address === address && o.leaving, [])[0] ?? null;
        }
        property bool sawPlayIn: false
        function mark() {
            requests.reload();
            reqs = requests.text().split("\n").length;
        }
        function since() {
            requests.reload();
            return requests.text().split("\n").slice(reqs - 1).join("\n");
        }
        readonly property var closes: /window\.close\(/
        readonly property var moves: /window\.move\(/
        function centre(item) {
            return item.mapToItem(null, item.width / 2, item.height / 2);
        }

        Component.onCompleted: run.steps([
            [() => Quickshell.screens.length === 3, () => {
                    data.reload();
                    t.orig = data.text();
                    t.open();
                }],
            [() => ov.shown && t.win("DP-9")?.qw.active && t.cards("DP-9").length === 2, () => {
                    t.up("Super+Tab");
                    t.check("each monitor its own workspaces", t.cards("DP-4").map(c => c.modelData.id).join() === "1" && t.cards("DP-9").map(c => c.modelData.id).join() === "11,12" && t.cards("DP-6").map(c => c.modelData.id).join() === "21");
                    t.check("the active workspace is picked, one card carries the ring", t.picked("DP-9") === "11", t.picked("DP-9"));
                    t.check("the active one is marked", t.cards("DP-9")[0].isActive && !t.cards("DP-9")[1].isActive);
                    t.check("a resting pointer picks nothing elsewhere", t.picked("DP-4") === "" && t.picked("DP-6") === "", t.picked("DP-4") + "|" + t.picked("DP-6"));
                    input.keyClick(Qt.Key_Down);
                    t.check("Down: the next card", t.picked("DP-9") === "12", t.picked("DP-9"));
                    input.keyClick(Qt.Key_Down);
                    t.check("Down past the last: the first", t.picked("DP-9") === "11", t.picked("DP-9"));
                    input.keyClick(Qt.Key_End);
                    t.check("End: the last", t.picked("DP-9") === "12", t.picked("DP-9"));
                    input.keyClick(Qt.Key_Home);
                    t.check("Home: the first", t.picked("DP-9") === "11", t.picked("DP-9"));
                    t.pointTo("DP-9", 1);
                    t.check("the pointer on a card picks it, and only it", t.picked("DP-9") === "12", t.picked("DP-9"));
                    input.keyClick(Qt.Key_Up);
                    t.check("the keys still move it after the pointer", t.picked("DP-9") === "11", t.picked("DP-9"));
                    t.pointTo("DP-4", 0);
                    t.check("on another monitor the card under the pointer is picked", t.picked("DP-4") === "1", t.picked("DP-4"));
                    t.check("and the main monitor still one", t.picked("DP-9") === "11", t.picked("DP-9"));
                    t.dispatched = t.workspaceDispatches().length;
                    input.keyClick(Qt.Key_Down);
                    input.keyClick(Qt.Key_Return);
                }],
            [() => t.closedClean(), () => {
                    t.check("Enter goes to the picked workspace", t.workspaceDispatches().slice(t.dispatched).join() === "12", t.workspaceDispatches().join());
                    t.dispatched = t.workspaceDispatches().length;
                    t.open();
                }],
            [() => ov.shown && t.win("DP-9")?.qw.active, () => {
                    t.up("again");
                    input.keyClick(Qt.Key_Escape);
                }],
            [() => t.closedClean(), () => {
                    t.check("Escape goes nowhere", t.workspaceDispatches().length === t.dispatched, t.workspaceDispatches().join());
                    t.open();
                }],
            [() => ov.shown && t.win("DP-9")?.qw.active, () => {
                    input.mouseClick(t.win("DP-6").contentItem, 10, 10);
                }],
            [() => t.closedClean(), () => {
                    t.check("a click outside goes nowhere", t.workspaceDispatches().length === t.dispatched, t.workspaceDispatches().join());
                    t.open();
                }],
            [() => ov.shown && t.win("DP-9")?.qw.active, () => {
                    ov.lastToggle = 0;
                    ov.toggleAt("DP-4");
                }],
            [() => t.closedClean(), () => {
                    t.check("the toggle goes nowhere", t.workspaceDispatches().length === t.dispatched, t.workspaceDispatches().join());
                    t.open();
                }],
            [() => ov.shown && t.win("DP-9")?.qw.active && t.cards("DP-9").length === 2, () => {
                    input.keyClick(Qt.Key_End);
                    t.check("End: the last workspace picked", t.picked("DP-9") === "12", t.picked("DP-9"));
                    // Its last windows close, Hyprland drops the workspace; the pick pointed
                    // past the end, no card had the ring, and Enter threw.
                    t.setData(d => {
                        d.clients = d.clients.filter(c => c.workspace.id !== 12);
                        d.workspaces = d.workspaces.filter(w => w.id !== 12);
                    });
                    events.send(["closewindow>>a4", "closewindow>>a5", "destroyworkspace>>12"]);
                }],
            [() => t.cards("DP-9").length === 1, () => {
                    t.check("the last workspace gone while open: a card is still picked", t.picked("DP-9") === "11", t.picked("DP-9") + " sel " + ov.sel);
                    input.keyClick(Qt.Key_Return);
                }],
            [() => t.closedClean(), () => {
                    t.check("and Enter acts on it: the overview leaves", !ov.mapped);
                    data.setText(t.orig);
                    t.open();
                }],
            // Delete closes the picked card's window the keys act on (its last used one).
            // A dispatch reaches the stand-in Hyprland a moment later: each is checked in the next step.
            [() => ov.shown && t.win("DP-9")?.qw.active && t.cards("DP-9").length === 2 && t.thumbs("DP-9", 0).length === 2, () => {
                    t.check("the keys act on the picked card's last used window", t.thumbs("DP-9", 0).filter(w => w.keyed).map(w => w.modelData.address).join() === "0xa1", t.thumbs("DP-9", 0).filter(w => w.keyed).map(w => w.modelData.address).join());
                    t.mark();
                    input.keyClick(Qt.Key_Delete);
                }],
            [() => t.closes.test(t.since()), () => {
                    t.check("Delete closes that window", /window\.close\(\{ window = "address:0xa1" \}\)/.test(t.since()), t.since());
                    t.check("and the overview stays", ov.shown);
                    t.setData(d => d.clients = d.clients.filter(c => c.address !== "0xa1"));
                    events.send(["closewindow>>a1"]);
                }],
            [() => t.thumbs("DP-9", 0).length === 1, () => {
                    t.check("the pick lands on the neighbour", t.thumbs("DP-9", 0)[0].keyed && t.thumbs("DP-9", 0)[0].modelData.address === "0xa2");
                    t.check("the closed window's preview plays out instead of vanishing", t.leavingThumb("DP-9", "0xa1") !== null);
                }],
            [() => t.leavingThumb("DP-9", "0xa1") === null, () => {
                    // A window that opens while the overview is open plays in on its card.
                    t.setData(d => {
                        const a = Object.assign({}, d.clients.find(c => c.address === "0xa2"));
                        a.address = "0xa9";
                        a.focusHistoryID = 99;
                        d.clients.push(a);
                    });
                    events.send(["openwindow>>a9,11,app,Opened"]);
                }],
            [() => {
                    const n = t.thumb("DP-9", "0xa9");
                    if (n && n.opacity < 1)
                        t.sawPlayIn = true;
                    return n !== null && n.opacity === 1;
                }, () => {
                    t.check("a window opened while open plays in", t.sawPlayIn);
                    t.setData(d => d.clients = d.clients.filter(c => c.address !== "0xa9"));
                    events.send(["closewindow>>a9"]);
                }],
            [() => t.thumb("DP-9", "0xa9") === null && t.leavingThumb("DP-9", "0xa9") === null, () => {
                    t.mark();
                    input.keyClick(Qt.Key_Down, Qt.ShiftModifier);
                }],
            [() => t.moves.test(t.since()), () => {
                    t.check("Shift+Down moves the window to the next workspace, silently", /window\.move\(\{ window = "address:0xa2", workspace = "12", follow = false \}\)/.test(t.since()), t.since());
                    t.check("and the pick goes with it", t.picked("DP-9") === "12", t.picked("DP-9"));
                    // Side by side, as tiled windows are, so each preview can be hit.
                    t.setData(d => {
                        d.clients.find(c => c.address === "0xa2").workspace = { id: 12, name: "12" };
                        const at = { "0xa4": [2560, 0], "0xa5": [3860, 0], "0xa2": [2560, 850] };
                        for (const c of d.clients)
                            if (at[c.address])
                                c.at = at[c.address];
                    });
                    events.send(["movewindowv2>>a2,12,12"]);
                }],
            [() => t.thumbs("DP-9", 1).length === 3 && t.thumb("DP-9", "0xa5")?.x > 0, () => {
                    // A drag of a window from card 2 onto card 1.
                    const from = t.centre(t.thumb("DP-9", "0xa4"));
                    const to = t.centre(t.cards("DP-9")[0]);
                    const w = t.win("DP-9").contentItem;
                    t.mark();
                    input.mousePress(w, from.x, from.y);
                    for (let i = 1; i <= 8; i++)
                        input.mouseMove(w, from.x + (to.x - from.x) * i / 8, from.y + (to.y - from.y) * i / 8, -1, Qt.LeftButton);
                    t.check("while dragged the card under the pointer is the one picked", t.picked("DP-9") === "11", t.picked("DP-9"));
                    input.mouseRelease(w, to.x, to.y);
                }],
            [() => t.moves.test(t.since()), () => {
                    t.check("a window dragged onto another card moves there", /window\.move\(\{ window = "address:0xa4", workspace = "11", follow = false \}\)/.test(t.since()), t.since());
                    t.check("the drag focused nothing and the overview stays", ov.shown && t.workspaceDispatches().length === t.dispatched, t.since());
                    t.mark();
                    const m = t.centre(t.thumb("DP-9", "0xa5"));
                    input.mouseClick(t.win("DP-9").contentItem, m.x, m.y, Qt.MiddleButton);
                }],
            [() => t.closes.test(t.since()), () => {
                    t.check("a middle click closes a window", /window\.close\(\{ window = "address:0xa5" \}\)/.test(t.since()), t.since());
                    input.keyClick(Qt.Key_Escape);
                }],
            [() => t.closedClean(), () => {
                    t.check("Escape after all that goes nowhere", t.workspaceDispatches().length === t.dispatched, t.workspaceDispatches().join());
                }]
        ])
    }
}
