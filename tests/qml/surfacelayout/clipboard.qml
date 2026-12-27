import QtQuick
import Quickshell
import "kit/qs"

// The clipboard picker laid out on real-shaped content: its history on one monitor at Size
// Small, Normal and Large, the entries copied text like real window titles (a stand-in cliphist,
// tests/qml/surfacelayout/cliphist, answers with tests/fixtures/real/window-titles.json). The
// windows are the surface's own (surfaces/clipboard/Clipboard.qml: the same box), kit's Overlay as
// StandInOverlay. `drift test surfacelayout` (surfacelayout2x) runs it at QT_SCALE_FACTOR 1 (2); the checks are
// layout.js's (LayoutCheck.qml).
ShellRoot {
    id: shell

    readonly property alias picker: picker

    ClipboardState {
        id: picker
    }

    Variants {
        model: Quickshell.screens

        StandInOverlay {
            id: win
            owner: picker
            motion: Config.motion
            boxY: Math.round(height * 0.16)
            boxWidth: Math.min(Config.width, width - 80)
            boxHeight: Math.min(panel.naturalHeight, height - boxY - 60)
            Component.onCompleted: t.boxes[modelData.name] = box

            Card {
                id: panel
                picker: shell.picker
                anchors.fill: parent
                focusOnShow: win.active
            }
        }
    }

    TestRun {
        id: run
        patience: 30000
    }

    LayoutCheck {
        id: check
        runner: run
        where: "clipboard, scale " + (Quickshell.env("QT_SCALE_FACTOR") || "1")
    }

    Item {
        id: t

        property var boxes: ({})
        function sized(size) {
            return [
                [() => !picker.mapped, () => {
                        DriftSettings.set("driftClipboard", "size", size);
                        picker.toggleOn("DP-9");
                    }],
                [() => picker.shown && picker.shownEntries.length >= 10 && check.settled(t.boxes["DP-9"]), () => {
                        check.measure(t.boxes["DP-9"], size + " history");
                        picker.close("Escape");
                    }]
            ];
        }

        Component.onCompleted: run.steps([[() => Quickshell.screens.length === 3 && t.boxes["DP-9"], () => {}]].concat(t.sized("small"), t.sized("normal"), t.sized("large"), [() => check.report(3)]))
    }
}
