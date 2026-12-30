pragma Singleton
import QtQuick
import Quickshell

// The list properties of the desktop entries (keywords, command) as plain arrays, by id. Never read
// them from an entry in a binding: Quickshell changes an entry's properties in one update group, and
// Qt 6.12 calls freed memory when the engine collects such a list while the group is being told
// (QTBUG-153365, a segfault at some rescan of the .desktop files). They are copied here after a scan,
// outside any binding, and the lists read for it are collected at once.
Singleton {
    id: root

    property var lists: ({})

    function keywords(entry) {
        return lists[entry?.id]?.keywords ?? [];
    }
    function command(entry) {
        return lists[entry?.id]?.command ?? [];
    }

    function read() {
        const out = {};
        for (const e of DesktopEntries.applications.values)
            out[e.id] = {
                keywords: Array.from(e.keywords ?? []),
                command: Array.from(e.command ?? [])
            };
        lists = out;
        Qt.callLater(gc);
    }

    Component.onCompleted: read()

    Connections {
        target: DesktopEntries
        function onApplicationsChanged() {
            Qt.callLater(root.read);
        }
    }
}
