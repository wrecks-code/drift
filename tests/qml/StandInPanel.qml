import QtQuick
import Quickshell
import "standins.js" as StandIns

// Quickshell's PanelWindow for the headless window tests: a layer surface has no offscreen
// backend, so `drift test` copies a surface file whose windows are PanelWindows with them renamed to
// this (run_three_monitors' `stand_in`). A plain window on its screen; the layer-shell settings are
// dropped, the keyboard focus becomes `keyboard`: a window that asks for it takes the keyboard when it
// shows or asks, as a layer gets it from Hyprland.
// The test shell finds them in standins.js.
FloatingWindow {
    id: win

    component Edges: QtObject {
        property bool top
        property bool bottom
        property bool left
        property bool right
    }

    property int exclusionMode
    property int exclusiveZone
    property bool focusable
    property bool aboveWindows
    readonly property Edges anchors: Edges {}
    readonly property Edges margins: Edges {}
    readonly property var qw: contentItem.Window.window
    // WlrKeyboardFocus: 0 None, else it wants the keyboard.
    property int keyboard: 0
    readonly property bool wantsKeys: visible && keyboard !== 0

    implicitWidth: 1280
    implicitHeight: 800
    onWantsKeysChanged: if (wantsKeys)
        Qt.callLater(() => win.qw?.requestActivate())
    Component.onCompleted: StandIns.add(win)
    Component.onDestruction: StandIns.remove(win)
}
