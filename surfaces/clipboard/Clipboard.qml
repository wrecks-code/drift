import QtQuick
import Quickshell
import Quickshell.Wayland
import "kit/qs"

// drift · Clipboard: the clipboard history (cliphist) on Super+V. A search, filters for text,
// pictures, files and links, the list on the left and the selected entry in full on the right.
// Enter pastes into the window you came from (Shift+Enter only copies; the setting swaps them),
// Delete removes an entry. Opens on the monitor it was toggled on; Escape or a click outside
// closes it. Pasting waits until the picker is gone and the keyboard is back with that window.
Scope {
    id: scope

    readonly property alias picker: root

    function toggleOn(name) {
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

    ClipboardState {
        id: root
    }

    Variants {
        model: Quickshell.screens

        Overlay {
            id: win
            owner: root
            WlrLayershell.namespace: "drift-clipboard"
            motion: Config.motion
            dim: Config.dim
            boxY: Math.round(height * 0.16)
            boxWidth: Math.min(Config.width, width - 80)
            boxHeight: Math.min(panel.naturalHeight, height - boxY - 60)
            Connections {
                target: root
                function onSelectedChanged() {
                    win.kick();
                }
            }

            Card {
                id: panel
                picker: root
                anchors.fill: parent
                focusOnShow: win.active
            }
        }
    }
}
