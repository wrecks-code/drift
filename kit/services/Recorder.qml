pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "../qs"

// Drift's own screen recording (the Screenshots part's drift-record): wf-recorder's pid while one
// runs (its pid file in drift-record's runtime folder), else 0. One reader for everyone who shows
// it (Quick Settings' tile, the privacy pill).
Singleton {
    id: root


    // Stops it as its key does: drift-record, still waiting, saves the file and says so.
    function stop(pid) {
        const p = pid ?? root.pid;
        if (p <= 0)
            return false;
        stopper.command = ["kill", "-INT", String(p)];
        stopper.running = true;
        return true;
    }

    readonly property int pid: own.pid || old.pid
    component PidFile: LiveFile {
        property int pid: 0
        onRead: text => pid = parseInt(text) || 0
        onGone: pid = 0
    }
    // $XDG_RUNTIME_DIR/drift/record/pid; a recording started by an older version keeps drift-record/pid.
    RuntimeDir {
        id: dir
        name: "record"
        legacy: "drift-record"
    }
    PidFile {
        id: own
        path: dir.file("pid")
    }
    PidFile {
        id: old
        path: dir.legacyFile("pid")
    }
    Process {
        id: stopper
    }
}
