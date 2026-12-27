import QtQuick
import Quickshell
import Quickshell.Io

// Headless test of the dock's right-click menu (surfaces/dock/DockMenu.qml) with a stand-in dock
// (Host.qml, held to Dock.qml's names): the rows and their order for an app with its own actions and two windows, an action started
// through Launch.app with its own command (a stub systemd-run logs it in calls.log), and
// closing as the last row, shown only while the app has windows, and no second "New window"
// for an app with its own new-window action (drift-test-beta).
// `drift test dockmenu` runs it offscreen with surfaces/dock linked in next to it and a test app
// (drift-test-alpha.desktop, one action "New Private Window") in the test HOME.
ShellRoot {
    id: shell

    // What DockMenu reads of the dock (Host.qml, held to Dock.qml's names).
    Host {
        id: host
    }

    FloatingWindow {
        implicitWidth: 600
        implicitHeight: 600
        visible: true

        DockMenu {
            id: menu
            host: host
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
        patience: 5000
    }

    Item {
        id: t

        // How many windows the menu's Close row closed.
        property int closed: 0
        function check(name, ok, info) {
            run.check(name, ok, info);
        }

        // The menu's rows top to bottom, as shown: a separator is "—".
        function rows(item, out) {
            out = out ?? [];
            for (const c of item.children) {
                if (c.separator !== undefined && c.clicked !== undefined) {
                    if (c.visible)
                        out.push(c);
                } else {
                    rows(c, out);
                }
            }
            return out;
        }
        function texts() {
            return rows(menu).map(r => r.separator ? "—" : r.text).join(" | ");
        }
        function row(text) {
            return rows(menu).find(r => !r.separator && r.text === text) ?? null;
        }
        function started() {
            calls.reload();
            return calls.text().split("\n").filter(x => x.indexOf("systemd-run") === 0 && x.indexOf("--version") < 0);
        }
        function win(title) {
            return {
                title: title,
                wayland: {
                    activate: () => {},
                    close: () => t.closed++
                }
            };
        }

        Component.onCompleted: run.steps([
            // the test app's desktop entry
            [() => DesktopEntries.byId("drift-test-alpha") !== null, () => {
                    host.groups = {
                        "drift-test-alpha": [t.win("One"), t.win("Two")]
                    };
                    host.menuKey = "drift-test-alpha";
                }],
            // the menu open
            [() => menu.open && t.row("New Private Window") !== null, () => {
                    const s = t.texts();
                    t.check("the app's own action is listed", s.indexOf("New Private Window") >= 0, s);
                    t.check("… above New window", s.indexOf("New Private Window") < s.indexOf("New window"), s);
                    t.check("rows in order, Close last", s === "One | Two | — | New Private Window | New window | Keep in dock | — | Dock settings… | — | Close all 2 windows", s);
                    t.row("New Private Window").clicked();
                    t.check("a row closes the menu", !menu.open);
                }],
            // the action started
            [() => t.started().length === 1, () => {
                    const l = t.started()[0];
                    t.check("the action's own command, in its app's scope", l.indexOf("-- drift-test-app alpha --private") >= 0 && l.indexOf("app-drift-drift_test_alpha-") >= 0, l);
                    host.menuKey = "drift-test-alpha";
                }],
            // the menu open again
            [() => menu.open && t.row("Close all 2 windows") !== null, () => {
                    t.row("Close all 2 windows").clicked();
                    t.check("Close closes every window of the app", t.closed === 2, t.closed);
                    t.check("… and the menu", !menu.open);
                    host.groups = {};
                    host.menuKey = "drift-test-alpha";
                }],
            // the menu open without windows
            [() => menu.open && t.row("New window") !== null && t.row("Close window") === null, () => {
                    const s = t.texts();
                    t.check("no windows: no Close row, Dock settings… last", s === "New Private Window | New window | Keep in dock | — | Dock settings…", s);
                    host.menuKey = "";
                    t.check("closed: it leaves with its app and rows", !menu.open && menu.key === "drift-test-alpha" && t.texts() === s, menu.key + " | " + t.texts());
                }],
            // the menu closed
            [() => !menu.open && DesktopEntries.byId("drift-test-beta") !== null, () => {
                    host.menuKey = "drift-test-beta";
                }],
            // the menu open for an app with its own new-window action
            [() => menu.open && t.row("New Window") !== null, () => {
                    const s = t.texts();
                    t.check("the app's own New Window only, no second one", s === "New Window | Keep in dock | — | Dock settings…", s);
                }]
        ])
    }
}
