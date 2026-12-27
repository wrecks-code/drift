import QtQuick
import Quickshell

// drift · Desktop's own test (`drift test desktop`, and every commit that changes surfaces/desktop or
// parts/desktop): `drift test` links the surface's files in next to this one, with tests/qml/TestRun.qml,
// and runs it on a headless sway of its own. Each step waits for what it checks (TestRun's steps), a
// check prints DRIFT-TEST FAIL <name>; the last line is the result. What a right click hit is
// desktop.js's (tests/unit/desktop.test.mjs); here its answer comes in by hand.
ShellRoot {
    Desktop {
        id: surface
    }

    TestRun {
        id: run
    }

    Component.onCompleted: run.steps([
        [() => Quickshell.screens.length > 0, () => surface.answer({ monitor: Quickshell.screens[0].name, x: 100, y: 100 })],
        [() => surface.shown && surface.mapped, () => {
            run.check("a right click on the empty desktop opens it", surface.shown && surface.mapped);
            run.check("the panel's corner is at the pointer", surface.panelBox.x === 100 && surface.panelBox.y === 100, JSON.stringify(surface.panelBox));
            // A right click on the panel itself moves nothing.
            surface.answer({ monitor: Quickshell.screens[0].name, x: 110, y: 110 });
            run.check("a right click on the panel leaves it open", surface.shown);
            surface.answer(null);
        }],
        [() => !surface.shown && !surface.mapped, () => {
            run.check("a right click on a window closes it, and the window goes once the panel has left", !surface.shown && !surface.mapped);
            surface.openAt(Quickshell.screens[0].name, 50, 60);
        }],
        [() => surface.shown && surface.mapped, () => surface.close()],
        [() => !surface.shown && !surface.mapped, () => run.check("close() takes the panel and then the window away", true)]
    ])
}
