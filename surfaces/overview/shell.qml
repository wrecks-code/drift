import QtQuick
import Quickshell
import Quickshell.Hyprland
import "kit/qs"

SurfaceShell {
    surface: surface
    Overview {
        id: surface
    }

    // Super+Tab in hypr/drift/binds.lua dispatches hl.dsp.global("driftoverview:toggle-<monitor>") for the
    // monitor under the pointer: no process spawned, same as the launcher.
    ToggleShortcuts {
        appid: "driftoverview"
        press: name => surface.toggleAt(name)
    }

    // qs -c overview ipc call overview toggle
    SurfaceIpc {
        target: "overview"
        function toggle(): void {
            surface.atPointer(name => surface.toggleAt(name));
        }
    }
}
