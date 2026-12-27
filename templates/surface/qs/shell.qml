import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import "kit/qs"

SurfaceShell {
    $Name {
        id: surface
    }

    // A Hyprland bind dispatches hl.dsp.global("$appid:toggle-<monitor>") for the monitor under
    // the pointer: no process spawned.
    ToggleShortcuts {
        appid: "$appid"
        target: surface
    }

    // qs -c $name ipc call $name toggle
    IpcHandler {
        target: "$name"
        function toggle(): void {
            surface.toggleHere();
        }
        function close(): void {
            surface.close();
        }
    }
}
