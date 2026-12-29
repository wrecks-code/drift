import QtQuick
import "../../kit/bar"
import "../../kit/qs"
import "../../kit/motion"
import "../../kit/motion/motion.js" as M
import "voicecall.js" as V

// drift · Voice Call's pill, only during a call: the user's microphone and the others' faces; who
// talks is bright and has a ring. Host-free: `call`, `mute` and `deaf` come in as `source`.
DriftReveal {
    id: root

    property var look: ({})
    property var conf: ({})
    property bool expanded: true
    property var source: null

    readonly property var call: source?.call ?? null
    shown: call !== null
    cfg: look.motion ?? ({})

    // What it last showed stays while it leaves.
    readonly property Held last: Held {
        value: root.call
        when: root.call !== null
    }
    readonly property var list: V.faces(last.kept ?? null, conf.faces, conf.most)

    Row {
        spacing: root.look.pillGapSM

        FamilyIcon {
            id: own
            look: root.look
            materialName: root.source?.deaf ? "headset_off" : root.source?.mute ? "mic_off" : "mic"
            anchors.verticalCenter: parent.verticalCenter

            CallIcon {
                objectName: "own"
                anchors.fill: parent
                silence: V.silence(root.source ?? {})
                litColor: own.litColor
            }
        }

        BarDetail {
            look: root.look
            expanded: root.expanded
            visible: present
            anchors.verticalCenter: parent.verticalCenter

            Row {
                Repeater {
                    model: KeyedModel {
                        id: people
                        source: root.list.faces
                        key: m => m.id
                    }

                    delegate: DriftReveal {
                        id: slot
                        required property string key
                        required property bool leaving
                        readonly property var person: people.values[key] ?? ({})
                        shown: !leaving
                        cfg: root.look.motion
                        anchors.verticalCenter: parent.verticalCenter
                        onGone: people.done(key)

                        Face {
                            objectName: "face"
                            person: slot.person
                            size: root.look.iconSize + root.look.pillGapXS
                            ink: root.look.textColor
                            back: Qt.alpha(root.look.textColor, root.look.states.selected)
                            opacity: talking ? 1 : root.look.states.quiet

                            Behavior on opacity {
                                NumberAnimation {
                                    duration: M.moveMs(root.look.motion)
                                }
                            }
                        }
                    }
                }
                BarText {
                    look: root.look
                    leftPadding: root.look.pillGapXS
                    anchors.verticalCenter: parent.verticalCenter
                    visible: root.list.more > 0
                    text: "+" + root.list.more
                }
            }
        }
    }
}
