import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import "kit/qs"

SurfaceShell {
    surface: surface
    Launcher {
        id: surface
    }

    // Fast path: the Super bind in hypr/drift/binds.lua dispatches hl.dsp.global("driftlauncher:tap-<monitor>"),
    // a key of the user's "driftlauncher:toggle-<monitor>", for the monitor under the pointer, with no
    // process spawned (the IPC call below costs ~25 ms).
    ToggleShortcuts {
        appid: "driftlauncher"
        press: name => surface.tapOn(name)
        tap: name => surface.tapOn(name)
    }

    // The dock: a click on it while the launcher is open closes the launcher first.
    GlobalShortcut {
        appid: "driftlauncher"
        name: "close"
        onPressed: surface.close("dock")
    }

    // qs -c launcher ipc call launcher toggle
    SurfaceIpc {
        target: "launcher"
        // The monitor under the pointer, as every surface's IPC toggle (SurfaceState.toggleHere),
        // with the launcher's own tap (Landing).
        function toggle(): void {
            surface.atPointer(name => surface.tapOn(name));
        }
        function open(): void {
            surface.atPointer(name => surface.show(name));
        }
    }

    // Test hooks, not product IPC: `qs -c launcher ipc call test landingState`.
    IpcHandler {
        target: "test"
        // Landing, for scripts and the stress test: what it shows right now, and moving the
        // window of a card (side "left" | "right", index from the top) without the flight.
        function landingState(): string {
            return JSON.stringify({
                mode: surface.mode,
                mapped: surface.mapped,
                shown: surface.shown,
                screen: surface.targetScreen?.name ?? "",
                workspace: surface.landingWs,
                keyboard: surface.landingKeys,
                left: surface.sideWindows.left.length,
                right: surface.sideWindows.right.length
            });
        }
        function landingPull(side: string, index: int): void {
            const w = surface.sideWindows[side]?.[index];
            if (w)
                surface.pull(w, null);
        }
    }
}
