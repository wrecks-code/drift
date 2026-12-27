import QtQuick
import "../../kit/qs"

// drift · Running Tasks in the Drift bar: what drift-task was told runs, and which of it waits for the
// user. A click on a task, or a middle click on the pill for the next one, goes to its window.
TaskPill {
    id: root

    property var bar: null

    readonly property Tasks tasksData: Tasks {
        conf: root.conf
    }
    tasks: tasksData

    function quickAction() {
        if (tasksData.next)
            TaskFile.show(tasksData.next);
    }

    readonly property real popoutWidth: Sizes.popoutNormal
    readonly property Component popout: Component {
        Popout {
            tasks: root.tasksData
            onPicked: task => root.bar?.afterClose(() => TaskFile.show(task))
            onClearRequested: TaskFile.clearFinished()
        }
    }
}
