import QtQuick
import "../../kit/qs"

// drift · Work Time in the Drift bar: the workday from the machine's own time tracking (WorkDay),
// hidden without today's work file (Settings → Work Time says why). The popout shows what the
// workday needs (Popout.qml).
WorkPill {
    id: root

    readonly property WorkDay workData: WorkDay {
        conf: root.conf
    }
    day: workData

    readonly property real popoutWidth: Sizes.popoutNarrow
    readonly property Component popout: Component {
        Popout {
            look: root.look
            v: root.workData.v
            nowSec: root.workData.nowSec
        }
    }
}
