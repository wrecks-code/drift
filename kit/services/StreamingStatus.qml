pragma Singleton
import QtQuick
import Quickshell
import "../qs"

// What drift-streaming sees (the Game Streaming part): {sunshine, clients}, {} while it does
// not run. One reader for Quick Settings' tile and the Game Streaming page, as Recorder is
// for the recording. Its file: $XDG_RUNTIME_DIR/drift/streaming/status.json; a service started
// before the move writes drift-streaming/status.json, read for one release.
Singleton {
    id: root

    readonly property var status: own.status ?? old.status ?? ({})

    component StatusFile: LiveFile {
        property var status: null
        onRead: text => {
            try {
                status = JSON.parse(text);
            } catch (e) {
                status = {};
            }
        }
        onGone: status = null
    }

    RuntimeDir {
        id: dir
        name: "streaming"
        legacy: "drift-streaming"
    }
    StatusFile {
        id: own
        path: dir.file("status.json")
    }
    StatusFile {
        id: old
        path: dir.legacyFile("status.json")
    }
}
