import QtQuick
import Quickshell
import Quickshell.Io

// The root of every surface's shell.qml: `SurfaceShell { … }` in place of `ShellRoot`.
// - No hot reload unless DRIFT_HOT_RELOAD=1: Quickshell's file watch reloaded a surface while
//   `drift update` was still rewriting the checkout (docs/DEVELOPING.md).
// - `drift reload`: `qs -c <surface> ipc call drift reload` re-reads every file. Quickshell's own
//   watch misses changes that arrive through the shared-code links (kit, parts). The target is
//   "drift" in every surface (one Quickshell process each), so a surface's own IpcHandler keeps
//   its name: two handlers on one target do not merge, the second is dropped.
// - `surface:` the object SurfaceIpc's toggle / open / close / state act on (SurfaceHost).
ShellRoot {
    settings.watchFiles: Quickshell.env("DRIFT_HOT_RELOAD") === "1"

    property var surface: null
    onSurfaceChanged: SurfaceHost.surface = surface
    Component.onCompleted: SurfaceHost.surface = surface

    // api: drift reload (bin/drift_lib/reload.py, update.py)
    readonly property IpcHandler driftIpc: IpcHandler {
        target: "drift"
        function reload(): void {
            Quickshell.reload(false);
        }
    }
}
