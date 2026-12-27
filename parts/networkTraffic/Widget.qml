import QtQuick
import "../../kit/qs"
import "../../kit/launch"
import "../../kit/bar"

// drift · Network Traffic in the Drift bar: the apps behind the traffic while the popout is open
// (the total rates are the pill's); the popout's heading icon and a middle click open the system
// monitor.
NetPill {
    id: root

    property var bar: null
    property bool popoutOpen: false

    readonly property Net netData: Net {
        conf: root.conf
        appsWanted: root.popoutOpen
    }
    net: netData

    function quickAction() {
        SystemMonitor.open();
    }

    readonly property real popoutWidth: Sizes.popoutWide
    readonly property var popoutActions: [SystemMonitor.action(root.bar)]
    readonly property Component popout: Component {
        Popout {
            look: root.look
            net: root.netData
            active: root.popoutOpen
        }
    }
}
