import QtQuick
import Quickshell
import "kit/qs"

SurfaceShell {
    Polkit {
        id: surface
    }

    // qs -c polkit ipc call polkit registered
    SurfaceIpc {
        target: "polkit"
        // `drift doctor`: this is the session's polkit agent (false: another one holds it).
        function registered(): bool {
            return surface.agent.isRegistered;
        }
        // Escape's way out. `cancel`: the old name, kept for one release.
        function close(): void {
            surface.request.close("qs ipc call polkit close");
        }
        function cancel(): void {
            close();
        }
    }
}
