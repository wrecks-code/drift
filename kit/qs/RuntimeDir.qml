import QtQuick
import Quickshell
import Quickshell.Io

// A helper's folder for what lasts one login: $XDG_RUNTIME_DIR/drift/<name>, as StateDir is
// for ~/.local/state/drift/<part>. `name` is the helper without "drift-" (drift-record: "record"),
// the same folder the helper writes through drift_lib.paths.RUNTIME or `drift.runtime` in Lua.
// `ready` once the folder exists; bind a path to `file("x")`: empty until then. `legacy`: the
// folder the helper wrote before (`drift-record`), read for one release by `legacyFile("x")`,
// while a helper started before an update still writes there.
Process {
    id: rd

    required property string name
    property string legacy: ""
    property bool ready: false
    readonly property string dir: Paths.runtime + "/drift/" + name

    function file(f) {
        return ready ? dir + "/" + f : "";
    }
    function legacyFile(f) {
        return ready && legacy !== "" ? Paths.runtime + "/" + legacy + "/" + f : "";
    }

    running: Paths.runtime !== ""
    command: ["mkdir", "-p", dir]
    onExited: ready = true
}
