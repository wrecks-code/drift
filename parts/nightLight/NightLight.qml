import QtQuick
import Quickshell
import Quickshell.Io
import "../../kit/qs"

// drift · Night Light's state for the Quick Settings tile and the page: whether
// drift-night-light.service runs, and whether "On" holds the night colour all day (the file
// ~/.local/state/drift/nightLight/on, which drift-night-light reads). `toggle()` starts or stops
// the service (stopping ends "On" too); `setMode()` picks off, on or the schedule. Skipping a
// monitor during HDR is the service's job, not the tile's. Host-free; the host draws the tile.
Item {
    id: root

    property bool active: true
    property bool forced: false
    // "off", "on" or "schedule".
    readonly property string mode: !active ? "off" : (forced ? "on" : "schedule")
    // The forced "on" lives in the part's state folder (StateDir makes it).
    readonly property string onFile: stateDir.dir + "/on"
    StateDir {
        id: stateDir
        part: "nightLight"
    }

    function toggle() {
        setMode(active ? "off" : "schedule");
    }

    function setMode(m) {
        const file = m === "on" ? "touch \"$1\"" : "rm -f \"$1\"";
        toggleProc.command = ["sh", "-c", file + "; systemctl --user " + (m === "off" ? "stop" : "start") + " drift-night-light", "sh", onFile];
        toggleProc.running = true;
    }

    Process {
        id: toggleProc
        onExited: statusProc.running = true
    }

    Process {
        id: statusProc
        command: ["sh", "-c", "[ -e \"$1\" ] && echo on; systemctl --user is-active -q drift-night-light", "sh", root.onFile]
        running: true
        stdout: StdioCollector {
            id: status
        }
        onExited: exitCode => {
            root.active = exitCode === 0;
            root.forced = status.text.trim() === "on";
        }
    }
}
