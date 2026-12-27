import QtQuick
import "../../kit/motion"
import "../../kit/bar"

// drift · Running Tasks, drawn: how many wait for the user, how many are finished and how many run,
// each with its own icon and only while there is one. Host-free: the data as `tasks` (Tasks.qml), the
// host's look as `look`.
DriftReveal {
    id: root

    property var conf: ({})
    property var look: ({})
    property Tasks tasks: null

    // Keeps the last numbers while the pill leaves. Never all 0: a Row in a hidden slot does not
    // measure again when a child turns visible.
    property var sign: ({ waiting: 0, done: 0, running: 1, failed: false })
    readonly property var wanted: tasks?.sign ?? null
    onWantedChanged: if (wanted)
        sign = wanted

    shown: wanted !== null
    cfg: look.motion

    // One number with its icon; `gap` to the group before it.
    component Count: DriftReveal {
        id: group
        property int count: 0
        property string kind: "running"
        property string tone: "normal"
        property bool gap: false
        // The number it had stays while it leaves.
        readonly property Held held: Held {
            value: group.count
            when: group.count > 0
        }

        shown: count > 0
        cfg: root.look.motion

        Row {
            spacing: root.look.pillGapSM
            leftPadding: group.gap ? root.look.pillGapS + root.look.pillGapSM : 0

            FamilyIcon {
                id: icon
                look: root.look
                materialName: ({ running: "hourglass_top", waiting: "contact_support", done: "check_circle", failed: "warning" })[group.kind]
                tone: group.tone
                anchors.verticalCenter: parent.verticalCenter

                TaskIcon {
                    anchors.fill: parent
                    kind: group.kind
                    litColor: icon.litColor
                }
            }
            BarText {
                look: root.look
                tone: group.tone
                text: group.held.kept
            }
        }
    }

    Row {
        Count {
            kind: "waiting"
            tone: "attention"
            count: root.sign.waiting
        }
        Count {
            kind: root.sign.failed ? "failed" : "done"
            count: root.sign.done
            gap: root.sign.waiting > 0
        }
        Count {
            kind: "running"
            count: root.sign.running
            gap: root.sign.waiting + root.sign.done > 0
        }
    }
}
