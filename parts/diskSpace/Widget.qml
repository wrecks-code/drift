import QtQuick
import "../../kit/qs"

// drift · Disk Space in the Drift bar: the drive list; opening it reads the drives again.
DiskPill {
    id: root

    property var bar: null
    property bool popoutOpen: false
    onPopoutOpenChanged: if (popoutOpen)
        diskData.refresh()

    readonly property Disks diskData: Disks {
        conf: root.conf
    }
    disks: diskData

    readonly property real popoutWidth: Sizes.popoutNormal
    readonly property Component popout: Component {
        Popout {
            look: root.look
            disks: root.diskData
            onOpen: command => root.bar?.launch(command, "files")
        }
    }
}
