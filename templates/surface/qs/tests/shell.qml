import QtQuick
import Quickshell

// drift · $human's own test (`drift test $name`, and every commit that changes surfaces/$name or
// parts/$name): `drift test` links the surface's files in next to this one, with tests/qml/TestRun.qml,
// and runs it on a headless sway of its own. Each step waits for what it checks (TestRun's steps), a
// check prints DRIFT-TEST FAIL <name>; the last line is the result.
ShellRoot {
    $Name {
        id: surface
    }

    TestRun {
        id: run
    }

    // Open on the first screen, close, and the window goes once the panel has left.
    Component.onCompleted: run.steps([
        [() => Quickshell.screens.length > 0, () => surface.toggleOn(Quickshell.screens[0].name)],
        [() => surface.shown && surface.mapped, () => {
            run.check("the toggle opens it", surface.shown && surface.mapped);
            surface.close();
        }],
        [() => !surface.shown && !surface.mapped, () => {
            run.check("close() takes the panel and then the window away", !surface.shown && !surface.mapped);
        }]
    ])
}
