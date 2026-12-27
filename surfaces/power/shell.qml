import QtQuick
import Quickshell
import Quickshell.Hyprland
import "kit/qs"
import "parts/power"
import "kit/qs/power.js" as P

SurfaceShell {
    surface: surface
    Power {
        id: surface
    }

    // Battery warnings (notifications through the session's server).
    BatteryAlerts {}

    // A Hyprland bind dispatches hl.dsp.global("driftpower:toggle-<monitor>") for the monitor under
    // the pointer: no process spawned.
    ToggleShortcuts {
        appid: "driftpower"
        target: surface
    }

    // The launcher's Reboot, Power off and Log out: the menu opens on the monitor with that row
    // picked, and the hold confirms. `select-<id>-<monitor>`, the names power.js gives.
    Variants {
        model: Quickshell.screens
        Scope {
            id: perMonitor
            required property var modelData
            Variants {
                model: P.ACTIONS.filter(a => a.confirm)
                GlobalShortcut {
                    required property var modelData
                    appid: "driftpower"
                    name: P.selectShortcut(modelData, perMonitor.modelData.name)
                    onPressed: surface.toggleOn(perMonitor.modelData.name, modelData.id)
                }
            }
        }
    }

    // qs -c power ipc call power toggle
    SurfaceIpc {
        target: "power"
        // Settings → Power Menu → Show: open (no toggle) on the monitor it names, the settings window's.
        function openOnMonitor(monitor: string): void {
            surface.menu.open(monitor);
        }
    }
}
