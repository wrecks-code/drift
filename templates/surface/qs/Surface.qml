import QtQuick
import Quickshell
import Quickshell.Wayland
import "kit/qs"

// Drift · $human: $what
// Opens on the monitor under the pointer; Escape or a click outside (on any monitor) closes it.
// The files by role (docs/DEVELOPING.md → Surface files): ${Name}State.qml the state, Card.qml what a
// window shows, this file the windows: Overlay on every monitor (darkening, Appear, shadow, the
// keyboard on the panel's monitor).
Scope {
    id: scope

    function toggleOn(name) {
        root.toggleOn(name);
    }
    function toggleHere() {
        root.toggleHere();
    }
    function close() {
        root.close("IPC");
    }
    // For its test (tests/shell.qml): the panel is in; the window is there.
    readonly property bool shown: root.shown
    readonly property bool mapped: root.mapped

    ${Name}State {
        id: root
    }

    Variants {
        model: Quickshell.screens

        Overlay {
            id: win
            owner: root
            WlrLayershell.namespace: "$service"
            motion: Config.motion
            dim: Config.dim
            boxWidth: Config.width
            boxHeight: Math.round(Config.width / 2)

            Card {
                state: root
                active: win.active
                anchors.fill: parent
                focus: win.active
            }
        }
    }
}
