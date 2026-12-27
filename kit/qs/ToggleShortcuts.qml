import QtQuick
import Quickshell
import Quickshell.Hyprland

// The per-monitor toggle of a surface: a Hyprland bind dispatches
// hl.dsp.global("<appid>:toggle-<monitor>") for the monitor under the pointer, no process spawned.
// `target.toggleOn(name)` runs; `press` replaces that call (the launcher's tapOn). Only the press
// counts: Hyprland fires a press bind's shortcut again when the key is let go. A release bind sends
// nothing but the release, so it needs a name of its own: `tap` runs for "<appid>:tap-<monitor>".
Scope {
    id: root

    property string appid
    property var target: null
    property var press: name => root.target.toggleOn(name)
    property var tap: null

    Variants {
        model: Quickshell.screens
        GlobalShortcut {
            required property var modelData
            appid: root.appid
            name: "toggle-" + modelData.name
            onPressed: root.press(modelData.name)
        }
    }
    Variants {
        model: root.tap ? Quickshell.screens : []
        GlobalShortcut {
            required property var modelData
            appid: root.appid
            name: "tap-" + modelData.name
            onReleased: root.tap(modelData.name)
        }
    }
}
