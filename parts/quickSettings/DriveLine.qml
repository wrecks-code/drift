import QtQuick
import "../../kit/bar"
import "../../kit/bar/drives.js" as Drives
import "../../kit/qs"

// Quick Settings' last lines: how full each picked drive is, read when it opens.
Column {
    id: disk

    // Quick Settings' drives (drives.js: chosen).
    property var chosen: ""
    // Quick Settings' showDrives.
    property bool shown: true
    property alias found: scan.found
    // The share (percent) from which a drive's figure is bold: Disk Space's warning.
    property real threshold: 101
    readonly property var drives: Drives.chosen(scan.found, chosen)

    // The widest name, at most a third of the line: the meters start at one line.
    property real nameWidth: 0
    // The drives' lines that are not leaving (for tests).
    function lines() {
        return rows.rowItems();
    }
    function measure() {
        nameWidth = Math.min(width / 3, rows.rowItems().reduce((w, c) => Math.max(w, c.nameImplicit ?? 0), 0));
    }
    onWidthChanged: measure()

    visible: shown && drives.length > 0

    DriveScan {
        id: scan
        running: true
    }
    // A drive plugged in while Quick Settings is open grows in, one that goes shrinks away.
    KeyedColumn {
        id: rows
        width: disk.width
        source: disk.drives
        key: d => d.id
        onLiveChanged: Qt.callLater(disk.measure)

        delegate: DriveMeter {
            required property var modelData
            nameWidth: disk.nameWidth
            threshold: disk.threshold
            drive: modelData
            onNameImplicitChanged: Qt.callLater(disk.measure)
            Component.onCompleted: Qt.callLater(disk.measure)
        }
    }
}
