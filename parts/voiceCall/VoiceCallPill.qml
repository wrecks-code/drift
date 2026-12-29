import QtQuick
import "../../kit/bar"
import "../../kit/qs"
import "../../kit/motion"
import "../../kit/motion/motion.js" as M
import "voicecall.js" as V

// drift · Voice Call's pill, only during a call: everybody's face, who talks bright and
// with a ring; before them the struck-out microphone or headphones while the user is silent. Host-free: `call`, `mute` and `deaf` come in as `source`.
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
    readonly property Held lastState: Held {
        value: V.silence(root.source ?? {})
        when: root.call !== null
    }
    readonly property string silence: lastState.kept ?? ""
    readonly property Held struck: Held {
        value: root.silence
        when: root.silence !== ""
    }
    readonly property var list: V.faces(last.kept ?? null, conf.faces, conf.most)

    // Never narrower than one icon: without a width the bar hides the pill, and a hidden Row lays
    // nothing out, so faces that come could not give it one.
    Item {
        implicitWidth: Math.max(row.implicitWidth, root.look.iconSize)
        implicitHeight: row.implicitHeight

        Row {
            id: row
            spacing: root.look.pillGapSM

            DriftReveal {
                objectName: "own"
                shown: root.silence !== "" || !root.expanded || root.list.faces.length === 0
                visible: present
                cfg: root.look.motion
                anchors.verticalCenter: parent.verticalCenter

                FamilyIcon {
                    id: own
                    readonly property string silence: (root.expanded ? struck.kept : root.silence) ?? ""
                    look: root.look
                    materialName: silence === "deaf" ? "headset_off" : silence === "mute" ? "mic_off" : "mic"

                    CallIcon {
                        anchors.fill: parent
                        silence: own.silence
                        litColor: own.litColor
                    }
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
}
