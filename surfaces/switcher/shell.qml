import QtQuick
import Quickshell
import Quickshell.Hyprland
import "kit/qs"

SurfaceShell {
    surface: surface
    Switcher {
        id: surface
    }

    // Hyprland binds (hypr/drift/binds.lua) dispatch these for the monitor under the pointer, no process
    // spawned: Alt+Tab = next-<monitor>, Alt+Shift+Tab = prev-<monitor>, releasing Alt = commit.
    Variants {
        model: Quickshell.screens
        Scope {
            required property var modelData
            GlobalShortcut {
                appid: "driftswitcher"
                name: "next-" + modelData.name
                onPressed: surface.step(modelData.name, 1)
            }
            GlobalShortcut {
                appid: "driftswitcher"
                name: "prev-" + modelData.name
                onPressed: surface.step(modelData.name, -1)
            }
        }
    }
    GlobalShortcut {
        appid: "driftswitcher"
        name: "commit"
        // Fired from Hyprland's Alt-release bind, which delivers it as a release.
        onPressed: surface.commit()
        onReleased: surface.commit()
    }
    // Mouse button let go (Solaar rule): tap switches, after a hold the panel stays open.
    GlobalShortcut {
        appid: "driftswitcher"
        name: "release"
        onPressed: surface.release()
    }

    // qs -c switcher ipc call switcher next / commit
    SurfaceIpc {
        target: "switcher"
        function next(): void {
            surface.atPointer(name => surface.step(name, 1));
        }
        function prev(): void {
            surface.atPointer(name => surface.step(name, -1));
        }
        function commit(): void {
            surface.commit();
        }
        function release(): void {
            surface.release();
        }
    }
}
