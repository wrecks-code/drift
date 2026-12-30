pragma Singleton
import QtQuick
import Quickshell
import "plain.js" as Plain

// The keywords and the command of the desktop entries as plain arrays, by id, copied once after each
// scan (plain.js says why never from the entry itself). A scan changes entries one property at a time,
// so a binding that copied them itself would run again for every app; with these it follows once. An
// entry that is not in the list (a hidden one, or before the first scan ends) is read on the spot.
Singleton {
    id: root

    property var lists: ({})

    function keywords(entry) {
        return lists[entry?.id]?.keywords ?? Plain.copy(entry, "keywords") ?? [];
    }
    function command(entry) {
        return lists[entry?.id]?.command ?? Plain.copy(entry, "command") ?? [];
    }

    function read() {
        const out = {};
        for (const e of DesktopEntries.applications.values)
            out[e.id] = {
                keywords: Plain.copy(e, "keywords"),
                command: Plain.copy(e, "command")
            };
        lists = out;
    }

    Component.onCompleted: read()

    Connections {
        target: DesktopEntries
        function onApplicationsChanged() {
            Qt.callLater(root.read);
        }
    }
}
