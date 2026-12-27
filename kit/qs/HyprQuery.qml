import QtQuick
import Quickshell

// Monitors, workspaces, windows, the cursor … from Hyprland's request socket (HyprIpc: no
// process; hypr.js says why not Quickshell's own objects). `run()` asks; asked while a request is
// out, it asks again when that answer comes and only the newer answer reaches `done` (one that
// waits to be sent is the same ask). `done(r)` gets { monitors: […], …, raw } or null when Hyprland can't be read (warned once
// until it can again, tagged with `tag`). `running: true` asks once at the start.
QtObject {
    id: q

    property var what: ["monitors"]
    // The service that asks (drift-<surface>), in its warning: one name per service. Tests set their own.
    property string tag: "drift-" + Quickshell.shellDir.split("/").pop()
    property bool running: false
    property bool warned: false
    property bool again: false
    signal done(var r)

    function run() {
        if (!running)
            running = true;
        else if (!HyprIpc.waiting.includes(q))
            again = true;
    }

    // From HyprIpc. An answer older than the last ask is dropped for the next one.
    function answer(r) {
        running = false;
        if (again) {
            again = false;
            running = true;
            return;
        }
        if (!r && !warned)
            console.warn(`${tag}: cannot read Hyprland's ${what.join(", ")}`);
        warned = !r;
        done(r);
    }

    onRunningChanged: if (running)
        HyprIpc.ask(q)
    Component.onCompleted: if (running)
        HyprIpc.ask(q)
}
