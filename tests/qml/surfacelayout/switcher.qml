import QtQuick
import Quickshell
import "kit/qs"
import "standins.js" as StandIns

// The window switcher laid out on real-shaped content: its cells on one monitor at Size
// Small, Normal and Large, titled like real windows (tests/fixtures/real/window-titles.json: 300
// characters, right-to-left, CJK, emoji, empty, markup; bin/drift_lib/testing.py gives them to the
// stand-in Hyprland). `drift test surfacelayout` (surfacelayout2x) runs it at QT_SCALE_FACTOR 1 (2); the checks
// are layout.js's (LayoutCheck.qml).
ShellRoot {
    Switcher {
        id: sw
        pointerMs: 10000
    }

    TestRun {
        id: run
        patience: 30000
    }

    LayoutCheck {
        id: check
        runner: run
        where: "switcher, scale " + (Quickshell.env("QT_SCALE_FACTOR") || "1")
    }

    Item {
        id: t

        function panel() {
            return StandIns.windows.find(w => w.modelData?.name === "DP-9")?.contentItem ?? null;
        }
        function sized(size) {
            return [
                [() => !sw.mapped && !sw.grab, () => {
                        DriftSettings.set("driftSwitcher", "size", size);
                        sw.atPointer(name => sw.step(name, 1));
                    }],
                [() => sw.shown && sw.windows.length >= 10 && check.settled(t.panel()), () => {
                        check.measure(t.panel(), size + " cells");
                        sw.close("Escape");
                    }]
            ];
        }

        Component.onCompleted: run.steps([[() => Quickshell.screens.length === 3, () => {}]].concat(t.sized("small"), t.sized("normal"), t.sized("large"), [() => check.report(3)]))
    }
}
