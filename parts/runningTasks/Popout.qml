import QtQuick
import "../../kit/bar"
import "../../kit/bar/duration.js" as Duration
import "../../kit/qs"
import "tasks.js" as T

// drift · Running Tasks's popout: a row per task, waiting ones first, then running, then finished.
// Host-free: the data as `tasks` (Tasks.qml).
PopoutColumn {
    id: popout

    property Tasks tasks: null
    signal picked(var task)
    signal clearRequested

    KeyedColumn {
        width: parent.width
        source: popout.tasks?.list ?? []
        key: t => t.id

        delegate: Component {
            PopoutRow {
                id: row
                required property var modelData
                readonly property real spent: Math.max(0, (popout.tasks?.now ?? 0) - T.since(modelData))

                text: modelData.title
                description: T.line(modelData, popout.tasks?.list)
                value: T.finished(modelData) ? Duration.ago(spent) : Duration.spoken(spent, 2, "min")
                leadingSize: Sizes.iconM
                leading: Component {
                    TaskIcon {
                        kind: row.modelData.state
                        litColor: Colours.text
                    }
                }
                onClicked: popout.picked(modelData)
            }
        }
    }

    EmptyState {
        visible: (popout.tasks?.list.length ?? 0) === 0
        width: parent.width
        iconName: "hourglass_empty"
        text: "No tasks"
    }

    PopoutFooter {
        visible: popout.tasks?.anyFinished ?? false
        PillButton {
            text: "Clear finished"
            onClicked: popout.clearRequested()
        }
    }
}
