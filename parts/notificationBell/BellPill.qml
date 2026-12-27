import QtQuick
import "../../kit/motion"
import "../../kit/bar"

// drift · Notification Bell, drawn: the bell, struck through with do not disturb, with a dot or
// the number of waiting notifications; hollow and quiet while drift-notifications is not running. Host-free: settings as `conf`, the data as `bell`
// (Bell.qml), the host's look as `look`. Comes and goes with the Drift motion; `anchor` is the
// bell for the host's popouts.
DriftReveal {
    id: root

    property var conf: ({})
    property var look: ({})
    // Null while the host has not handed the data in yet, and while it takes it back on a reload:
    // the fade-out outlives it, so everything below reads it null-safe.
    property Bell bell: null
    readonly property Item anchor: box

    shown: bell?.shown ?? false
    cfg: look.motion

    Item {
        id: box
        // The count's gap grows and shrinks with it.
        implicitWidth: icon.width + count.implicitWidth + (count.natW > 0 ? count.anchors.leftMargin * count.implicitWidth / count.natW : 0)
        implicitHeight: icon.height

        FamilyIcon {
            id: icon
            look: root.look
            tone: away ? "quiet" : "normal"
            materialName: away ? "notification_important" : muted ? "notifications_off" : (unread ? "notifications_unread" : "notifications")
            readonly property bool unread: (root.bell?.hasUnread ?? false) && !root.conf.showCount
            readonly property bool muted: root.bell?.muted ?? false
            readonly property bool away: root.bell?.away ?? false

            BellIcon {
                anchors.fill: parent
                unread: icon.unread
                muted: icon.muted
                away: icon.away
                litColor: icon.litColor
                dotColor: root.look.error
            }
        }

        // The number comes and goes with the motion.
        DriftReveal {
            id: count
            shown: root.conf.showCount && (root.bell?.hasUnread ?? false)
            cfg: root.look.motion
            anchors.left: icon.right
            anchors.leftMargin: root.look.pillGapXS
            anchors.verticalCenter: icon.verticalCenter
            BarText {
                look: root.look
                text: root.bell?.count ?? 0
            }
        }
    }
}
