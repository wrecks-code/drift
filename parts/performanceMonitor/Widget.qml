import QtQuick
import "../../kit/qs"
import "../../kit/launch"
import "../../kit/bar"

// drift · Performance Monitor in the Drift bar: the numbers of every group and the top apps of the
// group under the pointer when the popout opens, with tabs to switch (the numbers are the pill's);
// the popout's heading icon and a middle click open the system monitor.
LoadPill {
    id: root

    property var bar: null
    property bool popoutOpen: false
    onPopoutOpenChanged: if (popoutOpen)
        loadData.open()

    readonly property Load loadData: Load {
        conf: root.conf
        // A narrow bar that drops the widget stops the readings too.
        running: !(root.bar?.dropped ?? false)
        pillGroups: root.groups
    }
    load: loadData

    function quickAction() {
        SystemMonitor.open();
    }

    readonly property real popoutWidth: Sizes.popoutNormal
    readonly property var popoutActions: [SystemMonitor.action(root.bar)]
    readonly property Component popout: Component {
        Popout {
            look: root.look
            load: root.loadData
            active: root.popoutOpen
        }
    }
}
