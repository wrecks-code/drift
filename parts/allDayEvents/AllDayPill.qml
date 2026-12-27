import QtQuick
import "../../kit/qs"
import "../../kit/bar"
import "../../kit/motion"
import "allday.js" as A
import "defaults.js" as D

// drift · All-Day Events' pill: each event's short form, the part of the title before the first
// ":" ("Holiday"); the rest folds away (`display`). Several events stand side by side.
DriftReveal {
    id: root

    property var look: ({})
    property var conf: ({})
    property bool expanded: true
    property AllDay days: null

    shown: (days?.items ?? []).length > 0
    cfg: look.motion ?? ({})

    Row {
        spacing: root.look.spaceXS

        FamilyIcon {
            id: dayIcon
            look: root.look
            materialName: "event"
            anchors.verticalCenter: parent.verticalCenter

            Glyph {
                anchors.fill: parent
                kind: "allday"
                litColor: dayIcon.litColor
            }
        }

        // Each event: its short form, the rest of the title folds away. A title cut for lack of a
        // colon ends in … while it is folded.
        // Keyed: Refresh slides an event in or out, the others stay.
        Repeater {
            model: KeyedModel {
                id: chips
                source: root.days?.items ?? []
                key: e => e.title + "|" + e.from + "|" + e.to
            }

            delegate: DriftReveal {
                id: chip
                required property string key
                required property bool leaving
                required property int index
                readonly property var modelData: chips.values[key] ?? ({ title: "" })
                shown: !leaving
                cfg: root.look.motion
                anchors.verticalCenter: parent.verticalCenter
                onGone: chips.done(key)

                Row {
                    id: entry
                    readonly property int index: chip.index
                    readonly property var modelData: chip.modelData
                    readonly property var form: A.shortForm(modelData.title, D.shortChars)

                    spacing: root.look.spaceXS

                    BarDot {
                        anchors.verticalCenter: parent.verticalCenter
                        look: root.look
                        visible: entry.index > 0
                    }

                    BarText {
                        anchors.verticalCenter: parent.verticalCenter
                        look: root.look
                        text: entry.form.head + (entry.form.cut && !root.expanded ? "…" : "")
                        wrapMode: Text.NoWrap
                    }

                    BarDetail {
                        anchors.verticalCenter: parent.verticalCenter
                        look: root.look
                        expanded: root.expanded

                        BarText {
                            look: root.look
                            text: entry.form.tail
                            width: Math.min(implicitWidth, root.conf.titleWidth * root.look.pillScale)
                            wrapMode: Text.NoWrap
                        }
                    }
                }
            }
        }
    }
}
