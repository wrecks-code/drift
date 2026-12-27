import QtQuick
import Quickshell.Io

// The IPC every surface answers to: `qs -c <surface> ipc call <surface> <verb>`.
// - toggle, open, close: on the monitor under the pointer, on the object SurfaceShell's `surface:`
//   names (a SurfaceState, or anything with toggleHere / atPointer + open / close). A surface whose
//   open or close works its own way declares that function again in its SurfaceIpc block.
// - state: a small JSON for tests and `drift doctor`: { target, mapped, shown, screen }.
// A surface's own verbs go in the same block (`SurfaceIpc { target: "dock"; function hold(…) … }`):
// two IpcHandlers on one target do not merge. docs/DEVELOPING.md lists every target and its verbs
// (lint checks the table).
IpcHandler {
    id: ipc

    function toggle(): void {
        SurfaceHost.surface?.toggleHere?.();
    }
    function open(): void {
        const s = SurfaceHost.surface;
        if (s?.atPointer && s?.open)
            s.atPointer(name => s.open(name));
    }
    function close(): void {
        SurfaceHost.surface?.close?.("IPC");
    }
    function state(): string {
        const s = SurfaceHost.surface;
        return JSON.stringify({
            target: ipc.target,
            mapped: !!s?.mapped,
            shown: !!s?.shown,
            screen: s?.screenName ?? ""
        });
    }
}
