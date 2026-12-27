import QtQuick
import Quickshell
import Quickshell.Wayland
import "kit/qs"

// drift · Power Menu on Super+X: reboot, log out, power off, suspend (and lock with a locker
// installed), each held to confirm. Opens on the monitor it was
// toggled on; Escape or a click outside closes it. The action runs once the menu is gone.
Scope {
    id: scope

    readonly property alias menu: root

    function toggleOn(name, pick) {
        if (pick)
            root.openWith(name, pick);
        else
            root.toggleOn(name);
    }
    function toggleHere() {
        root.toggleHere();
    }
    // SurfaceIpc's open: on the monitor under the pointer, never a toggle.
    function atPointer(fn) {
        root.atPointer(fn);
    }
    function open(name) {
        root.open(name);
    }
    function close() {
        root.close("IPC");
    }

    PowerState {
        id: root
    }

    Variants {
        model: Quickshell.screens

        Overlay {
            id: win
            owner: root
            WlrLayershell.namespace: "drift-power"
            motion: Config.motion
            dim: Config.dim
            boxWidth: panel.implicitWidth
            boxHeight: panel.implicitHeight
            moving: root.pressing !== "" || panel.resizing

            Card {
                id: panel
                menu: root
                anchors.fill: parent
                focusOnShow: win.active
            }
        }
    }
}
