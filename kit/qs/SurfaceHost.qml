pragma Singleton
import QtQuick

// The surface this Quickshell process runs (one per process), as SurfaceShell's `surface:` names
// it: SurfaceIpc's verbs act on it. Kept here, not on the IpcHandler, because every property of an
// IpcHandler is offered over IPC and an object cannot be.
QtObject {
    property var surface: null
}
