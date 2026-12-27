import QtQuick
import Quickshell
import Quickshell.Wayland

// For the Privacy service: one invisible 1 px layer on each monitor in `monitors`, changed
// every 400 ms. Hyprland reports a capture as stopped 500 ms after its last frame and sends a frame
// only when the monitor repaints; this repaint gives a client that still captures its next frame.
Scope {
    id: root

    property var monitors: []

    Timer {
        id: tick
        property bool odd: false
        interval: 400 // below Hyprland's 500 ms capture timeout, not a transition
        repeat: true
        running: true
        onTriggered: odd = !odd
    }

    Variants {
        model: Quickshell.screens.filter(s => root.monitors.indexOf(s.name) !== -1)
        // window-exempt: a 1 px window that keeps a monitor repainting for a capture, no panel
        PanelWindow {
            required property var modelData
            screen: modelData
            anchors {
                top: true
                left: true
            }
            implicitWidth: 1
            implicitHeight: 1
            exclusiveZone: 0
            color: "transparent" // an invisible window
            mask: Region {}
            WlrLayershell.namespace: "drift-privacy-frames"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            Rectangle {
                anchors.fill: parent
                color: "white" // colour-exempt: an invisible 1 px dot, not a colour anyone sees
                opacity: tick.odd ? 0.004 : 0.005 // colour-exempt: all but invisible, a change each tick so a frame is drawn
            }
        }
    }
}
