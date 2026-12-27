import QtQuick
import Quickshell
import "kit/qs"

// drift · Launcher's windows: its state (LauncherState.qml, which tests load alone) and one
// LauncherWindow per monitor, each showing Card.qml where the launcher is open.
LauncherState {
    id: root

    // One surface per monitor: the others only dim and close on a click.
    Variants {
        model: Quickshell.screens
        LauncherWindow {
            l: root
        }
    }
}
