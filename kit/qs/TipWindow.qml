import QtQuick
import Quickshell
import "../motion"

// The shared tooltip (Tip) in a window of its own under `owner`, so no popout, card or bar window
// cuts it off: a tray icon's name, a drive's details in Quick Settings. It takes no input:
// what lies under it keeps the pointer. Put it into the item it names.
// window-exempt: a child popup of its owner's window that takes no input (an empty mask): left mapped it catches no click, and it goes with its owner's window
PopupWindow {
    id: win

    required property Item owner
    property alias shown: tip.shown
    property alias text: tip.text

    anchor.item: owner
    anchor.rect.y: owner.height + Sizes.spaceXS
    anchor.rect.x: owner.width / 2
    anchor.edges: Edges.Top
    anchor.gravity: Edges.Bottom
    visible: tip.present
    color: "transparent"
    implicitWidth: tip.width
    // Room above the bubble to slide in from.
    implicitHeight: tip.height + Sizes.spaceS
    mask: Region {}

    Tip {
        id: tip
        y: Sizes.spaceS
        above: false
    }

    // Without it the bubble can stall halfway on a still screen.
    KeepAlive {
        running: tip.moving
    }
}
