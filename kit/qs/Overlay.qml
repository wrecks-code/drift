import QtQuick
import Quickshell
import Quickshell.Wayland
import "../motion"

// The window of a panel that takes over one monitor (clipboard, power menu, password dialog, a new
// surface), one per screen from a Variants. `owner` is the surface's SurfaceState. On the monitor it
// was opened on: darkened behind, the panel comes and goes with Appear, the keyboard is there, a
// click outside the panel closes it. Nothing on the other monitors (a window there stood
// over a fullscreen app): while the panel holds the keyboard (Exclusive), Hyprland hands its
// window every press, also one on another monitor, at a point outside the window; the click-outside
// area reaches far past the window to take it (STANDARDS: a click outside closes, and it does not
// reach an app there). The children fill the panel's box: boxWidth × boxHeight, centred, or
// `boxY` from the top; they exist on every monitor, so they bind to `active` (this window has the
// panel), not to `visible`. It repaints the monitor only while the panel moves: `moving` and
// kick() tell it what moves inside.
PanelWindow {
    id: win

    required property var modelData
    required property var owner
    property var motion
    property real dim: 0
    property real boxWidth
    property real boxHeight
    property real boxY: -1
    default property alias content: box.data
    // Something in the panel moves now; kick() when it starts to (a new selection).
    property bool moving: false
    function kick() {
        alive.kick();
    }

    readonly property bool main: modelData.name === owner.screenName
    readonly property bool active: visible && main

    screen: modelData
    // An owner without windowOn maps nothing: a failed binding would leave the window visible,
    // a fullscreen layer on every monitor.
    visible: typeof owner?.windowOn === "function" && owner.windowOn(modelData.name) === true
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: owner.shown && main ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    // Leaving ends with present = false: only then is the window unmapped.
    Appear {
        id: ap
        shown: win.owner.shown && win.active
        cfg: win.motion
        onPresentChanged: if (!present && win.active)
            win.owner.finish()
    }

    // Repaints while the panel comes or goes, while `moving` (a hold, a shake) and a moment after a
    // kick(), a hover, a press or Tab in it (motion/KeepAlive.qml).
    KeepAlive {
        id: alive
        running: win.active && (ap.running || win.moving)
        area: win.active ? box : null
    }

    Scrim {
        driver: ap
        dim: win.dim
        visible: win.main
    }

    ClickOutside {
        onClicked: win.owner.close("a click outside")
    }

    Item {
        id: box
        visible: win.main
        x: Math.round((win.width - width) / 2)
        y: win.boxY >= 0 ? win.boxY : Math.round((win.height - height) / 2)
        width: win.boxWidth
        height: win.boxHeight
        opacity: ap.o
        scale: ap.s
        transform: Translate {
            y: ap.lift
        }

        layer.enabled: win.main && (DriftSettings.shadow || ap.blur > 0.001)
        layer.effect: DriftShadow {
            driver: ap
        }
    }
}
