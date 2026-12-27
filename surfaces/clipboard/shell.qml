import QtQuick
import Quickshell
import Quickshell.Hyprland
import "kit/qs"

SurfaceShell {
    surface: surface
    Clipboard {
        id: surface
    }

    // A Hyprland bind dispatches hl.dsp.global("driftclipboard:toggle-<monitor>") for the monitor under
    // the pointer: no process spawned.
    ToggleShortcuts {
        appid: "driftclipboard"
        target: surface
    }

    // qs -c clipboard ipc call clipboard toggle
    SurfaceIpc {
        target: "clipboard"
        // Settings → Clipboard → Show: open (no toggle) on the monitor it names, the settings window's.
        function openOnMonitor(monitor: string): void {
            surface.picker.open(monitor);
        }
    }
}
