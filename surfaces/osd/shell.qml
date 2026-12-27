import QtQuick
import Quickshell
import Quickshell.Hyprland
import "kit/qs"

SurfaceShell {
    surface: surface

    Osd {
        id: surface
    }

    // Fired by binds in hypr/drift/binds.lua and by the bar (keep awake): no process spawned.
    component Signal: GlobalShortcut {
        appid: "driftosd"
    }
    Signal {
        name: "brightness-up"
        onPressed: surface.events.brightness(1)
    }
    Signal {
        name: "brightness-down"
        onPressed: surface.events.brightness(-1)
    }
    Signal {
        name: "volume-up"
        onPressed: surface.events.volumeStep(1)
    }
    Signal {
        name: "volume-down"
        onPressed: surface.events.volumeStep(-1)
    }
    Signal {
        name: "player-volume-up"
        onPressed: surface.events.playerVolumeStep(1)
    }
    Signal {
        name: "player-volume-down"
        onPressed: surface.events.playerVolumeStep(-1)
    }
    Signal {
        name: "keyboard-light-up"
        onPressed: surface.events.keyboardLight(1)
    }
    Signal {
        name: "keyboard-light-down"
        onPressed: surface.events.keyboardLight(-1)
    }
    Signal {
        name: "locks"
        onPressed: surface.events.checkLocks()
        onReleased: surface.events.checkLocks()
    }
    Signal {
        name: "awake-on"
        onPressed: surface.events.awake(true)
    }
    Signal {
        name: "awake-off"
        onPressed: surface.events.awake(false)
    }

    SurfaceIpc {
        target: "osd"
        // The volume popup, as a key press shows it. `popup`: the old name, kept for one release.
        function open(): void {
            surface.events.volume();
        }
        function toggle(): void {
            surface.shown ? close() : open();
        }
        function popup(): void {
            open();
        }
        function preview(screen: string): void {
            surface.preview(screen);
        }
    }
}
