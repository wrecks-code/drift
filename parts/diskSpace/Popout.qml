import QtQuick
import "../../kit/bar"
import "../../kit/qs"
import "../../kit/bar/drives.js" as Drives
import "../../kit/bar/units.js" as Units

// drift · Disk Space's drive list (the popout's content): one card per drive, a click opens
// it in the file manager. Host-free: `open(command)` hands the host the command line, which it
// starts once its popout has closed (bar.launch).
PopoutColumn {
    id: popout

    property var look: ({})
    property Disks disks: null

    signal open(var command)


    EmptyState {
        visible: (popout.disks?.listed ?? []).length === 0
        width: parent.width
        iconName: "hard_drive"
        text: "No drives to show"
    }

    // A drive that is plugged in grows in, one that goes shrinks away.
    KeyedColumn {
        width: popout.width
        source: popout.disks?.listed ?? []
        key: d => d.id

        delegate: DriveRow {
            required property var modelData
            width: popout.width
            drive: modelData
            threshold: popout.disks.threshold
            // Not mounted: nothing to open.
            enabled: modelData.mounted
            onClicked: popout.open(["xdg-open", modelData.mount])
        }
    }
}
