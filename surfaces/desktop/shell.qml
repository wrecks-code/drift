import QtQuick
import Quickshell
import "kit/qs"

SurfaceShell {
    surface: surface
    Desktop {
        id: surface
    }

    // A right click (hypr/drift/binds.lua) dispatches hl.dsp.global("driftdesktop:toggle-<monitor>"):
    // the menu opens where it was, if that is the empty desktop. No process spawned.
    ToggleShortcuts {
        appid: "driftdesktop"
        target: surface
        press: name => surface.toggleHere()
    }

    // qs -c desktop ipc call desktop toggle
    SurfaceIpc {
        target: "desktop"
        // The menu needs the click's place: open asks as a right click does, at the pointer,
        // on the empty desktop only; an open menu stays.
        function open(): void {
            if (!surface.mapped)
                surface.toggleHere();
        }
    }
}
