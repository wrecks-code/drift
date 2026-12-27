import QtQuick
import "../../kit/services"
import "tasks.js" as T

// drift · Running Tasks's data for one bar: the tasks its settings show, in their order, and the
// pill's sign.
QtObject {
    property var conf: ({})
    property var tasks: TaskFile.tasks
    readonly property real now: Now.ms
    readonly property var list: T.listed(tasks, Math.max(now, ...tasks.map(t => t.changed)), conf.keepMinutes)
    readonly property var sign: T.sign(list, conf.showRunning)
    readonly property bool anyFinished: list.some(T.finished)

    // The one to look at next: the first that waits, else the latest finished; null while all run.
    readonly property var next: list.find(t => t.state === "waiting") ?? list.find(T.finished) ?? null
}
