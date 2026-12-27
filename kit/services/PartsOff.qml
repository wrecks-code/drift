pragma Singleton
import QtQuick
import Quickshell
import "../qs"

// The parts switched off on this machine (`drift parts off <id>`: ~/.config/drift/off, one id a
// line, `#` starts a comment), read live: what offers another part's action asks first.
Singleton {
    id: root

    property var ids: []

    function on(partId) {
        return !ids.includes(partId);
    }

    LiveFile {
        path: Paths.config + "/off"
        onRead: text => root.ids = text.split("\n").map(l => l.split("#")[0].trim()).filter(l => l !== "")
        onGone: root.ids = []
    }
}
