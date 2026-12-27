import QtQuick
import Quickshell
import Quickshell.Io

// A part's folder for what it writes at runtime: ~/.local/state/drift/<part> (never
// settings.json, never next to the code). `ready` once the folder exists and the files in
// `moveIn` are moved into it: names that used to sit in `moveFrom` (next to the code,
// Quickshell.shellDir, unless a part's state moved from another folder).
// Bind a FileView's path to `file("x.json")`: empty until ready.
Process {
    id: sd

    required property string part
    property var moveIn: []
    property string moveFrom: Quickshell.shellDir
    property bool ready: false
    readonly property string dir: Paths.state + "/" + part

    function file(name) {
        return ready ? dir + "/" + name : "";
    }

    running: true
    command: ["sh", "-c", "d=$1; s=$2; shift 2; mkdir -p \"$d\" && for f; do [ -e \"$s/$f\" ] && [ ! -e \"$d/$f\" ] && mv \"$s/$f\" \"$d/\"; done; true", "sh", dir, moveFrom].concat(moveIn)
    onExited: ready = true
}
