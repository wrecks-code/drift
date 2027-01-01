import QtQuick
import Quickshell
import Quickshell.Wayland
import "kit/motion"
import "kit/qs"
import "popups.js" as P

// The windows of the stack at "Bottom centre" (NotifDeck): one per monitor and as large as it, so
// the stack can cross it on its way to another one; each is mapped only while the stack is on
// it, and only the stack takes the pointer. Layer and keyboard as in NotifPopups.
Variants {
    model: P.place(Config.conf.position, 0).deck ? Quickshell.screens : []

    // window-exempt: one per monitor, mapped by the popups it holds (deck.busy), as in NotifPopups
    PanelWindow {
        id: win

        required property var modelData

        screen: modelData
        visible: deck.busy
        color: "transparent"
        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.namespace: "drift-notifications"
        WlrLayershell.layer: Notifs.overlay ? WlrLayer.Overlay : WlrLayer.Top
        WlrLayershell.keyboardFocus: Notifs.replyingKey !== "" && deck.replying ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

        mask: Region {
            item: reach
        }
        Item {
            id: reach
            anchors.fill: deck
            anchors.margins: -deck.corner
        }

        KeepAlive {
            running: deck.moving
            area: deck
        }

        NotifDeck {
            id: deck
            screen: win.modelData.name
            area: Qt.rect(win.modelData.x, win.modelData.y, win.modelData.width, win.modelData.height)
            spot: Flight.spot(win.modelData)
        }
    }
}
