import QtQuick
import Quickshell
import Quickshell.Io
import "kit/qs"

// The power menu laid out on real-shaped content: its actions with what blocks them, the
// "… anyway?" question and the windows a log out left open, each named like a real window
// (tests/fixtures/real/window-titles.json). The windows are the surface's own
// (surfaces/power/Power.qml: the same box), kit's Overlay as StandInOverlay. The menu has no Size;
// `drift test surfacelayout` (surfacelayout2x) runs it at QT_SCALE_FACTOR 1 (2). The checks are layout.js's
// (LayoutCheck.qml).
ShellRoot {
    id: shell

    readonly property alias menu: menu

    PowerState {
        id: menu
    }

    Variants {
        model: Quickshell.screens

        StandInOverlay {
            id: win
            owner: menu
            motion: Config.motion
            boxWidth: panel.implicitWidth
            boxHeight: panel.implicitHeight
            Component.onCompleted: t.boxes[modelData.name] = box

            Card {
                id: panel
                menu: shell.menu
                anchors.fill: parent
                focusOnShow: win.active
            }
        }
    }

    FileView {
        id: titles
        path: Quickshell.env("DRIFT_FIXTURES") + "/window-titles.json"
        blockLoading: true
    }

    TestRun {
        id: run
        patience: 30000
    }

    LayoutCheck {
        id: check
        runner: run
        where: "power menu, scale " + (Quickshell.env("QT_SCALE_FACTOR") || "1")
    }

    Item {
        id: t

        property var boxes: ({})
        readonly property var names: JSON.parse(titles.text()).filter(s => s !== "")
        function box() {
            return t.boxes["DP-9"];
        }

        Component.onCompleted: run.steps([
            [() => Quickshell.screens.length === 3 && t.box() && menu.actions.length > 0, () => menu.toggleOn("DP-9")],
            [() => menu.shown && check.settled(t.box()), () => {
                    // What logind blocks, named by real apps, under every action that can be blocked.
                    const blocked = {};
                    for (const a of menu.actions)
                        if (a.inhibit)
                            blocked[a.inhibit] = t.names.slice(0, 3);
                    menu.blocked = blocked;
                }],
            [() => check.settled(t.box()), () => {
                    check.measure(t.box(), "actions, blocked");
                    menu.asking = (menu.actions.find(a => a.inhibit) ?? menu.actions[0]).id;
                }],
            [() => check.settled(t.box()), () => {
                    check.measure(t.box(), "the question");
                    menu.asking = "";
                    menu.stillOpen = t.names.map(n => ({ name: n }));
                    menu.closing = "list";
                }],
            [() => check.settled(t.box()), () => {
                    check.measure(t.box(), "windows still open");
                    check.report(3);
                }]
        ])
    }
}
