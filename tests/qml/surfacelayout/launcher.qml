import QtQuick
import QtTest
import Quickshell
import "kit/qs"
import "standins.js" as StandIns

// The launcher laid out on real-shaped content: its search and results on one monitor at
// Size Small, Normal and Large: empty, many results with a settings page among them, and the
// fixture app with a 60-character name (tests/fixtures/real/apps.json).
// `drift test surfacelayout` (surfacelayout2x) runs it at QT_SCALE_FACTOR 1 (2) (bin/drift_lib/testing.py,
// run_surface_layouts); the checks are layout.js's (LayoutCheck.qml).
ShellRoot {
    Launcher {
        id: l
        pointerMs: 10000
    }

    TestCase {
        id: input
        name: "launcher-layout"
        when: false
    }

    TestRun {
        id: run
        patience: 30000
    }

    LayoutCheck {
        id: check
        runner: run
        where: "launcher, scale " + (Quickshell.env("QT_SCALE_FACTOR") || "1")
    }

    Item {
        id: t

        function panel() {
            return StandIns.windows.find(w => w.modelData?.name === "DP-9")?.contentItem ?? null;
        }
        function retype(text) {
            for (const ch of l.q)
                input.keyClick(Qt.Key_Backspace);
            for (const ch of text)
                input.keyClick(ch);
        }
        function sized(size) {
            return [
                [() => !l.mapped && Date.now() - l.lastToggle > l.debounceMs, () => {
                        DriftSettings.set("driftLauncher", "size", size);
                        l.tapOn("DP-9");
                    }],
                [() => l.shown && check.settled(t.panel()), () => {
                        check.measure(t.panel(), size + " empty search");
                        t.retype("li");
                    }],
                [() => l.q === "li" && l.items.some(i => i.rec?.kind === "setting") && check.settled(t.panel()), () => {
                        check.measure(t.panel(), size + " results with a settings page");
                        t.retype("very long");
                    }],
                [() => l.q === "very long" && l.items.some(i => (i.name ?? i.title ?? "").length >= 60) && check.settled(t.panel()), () => {
                        check.measure(t.panel(), size + " a 60-character name");
                        input.keyClick(Qt.Key_Escape);
                    }]
            ];
        }

        Component.onCompleted: run.steps([[() => Quickshell.screens.length === 3, () => {}]].concat(t.sized("small"), t.sized("normal"), t.sized("large"), [() => check.report(9)]))
    }
}
