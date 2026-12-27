import QtQuick
import "../../kit/qs"
import qs.notifications

// drift · Notification Bell in the Drift bar: how many notifications are unread and do not disturb,
// from drift-notifications (NotifLink), or that it is not running. A click opens the list
// (NotifCentre), a middle click switches do not disturb (not while it is not running), right click
// its settings page.
BellPill {
    id: root

    property var bar: null

    readonly property Bell bellData: Bell {
        conf: root.conf
        session: ({
                notifications: NotifLink.unread,
                total: NotifLink.list.count,
                doNotDisturb: NotifLink.dndActive,
                running: NotifLink.connected
            })
    }
    bell: bellData

    function quickAction() {
        if (NotifLink.connected)
            NotifLink.toggleDnd();
    }

    // Super+N opens this popout: the notification list (docs/WIDGETS.md).
    readonly property bool notificationList: true
    readonly property real popoutWidth: Sizes.popoutWide
    // The list's own name, the same heading as on Super+N without a bell (BarStrip).
    readonly property string popoutTitle: "Notifications"
    readonly property var popoutActions: NotifLink.listActions
    readonly property Component popout: Component {
        NotifCentre {
            shownAtOnce: root.conf.listShown
            strip: root.bar.strip
        }
    }
}
