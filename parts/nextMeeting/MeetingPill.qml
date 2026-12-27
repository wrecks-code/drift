import QtQuick
import "../../kit/qs"
import "../../kit/bar"
import "../../kit/motion"
import "meetings.js" as M

// drift · Next Meeting's pill: the icon and the countdown; the title folds away (`display`, hover by
// default) and unfolds by itself shortly before the meeting and while it is "Now"
// (`titleLeadMinutes`), but never while the agenda is open.
DriftReveal {
    id: root

    property var look: ({})
    property var conf: ({})
    property bool expanded: true
    property bool popoutOpen: false
    property Meetings meetings: null

    readonly property bool titleShown: M.showTitle(conf.display, expanded, meetings?.next ?? null, meetings?.now ?? 0, conf.titleLeadMinutes, popoutOpen)

    shown: (meetings?.next ?? null) !== null
    cfg: look.motion ?? ({})

    Row {
        spacing: root.look.spaceXS

        FamilyIcon {
            id: meetingIcon
            look: root.look
            materialName: "calendar_today"
            tone: root.meetings.soon ? "attention" : "normal"
            anchors.verticalCenter: parent.verticalCenter

            Glyph {
                anchors.fill: parent
                kind: "calendar"
                litColor: meetingIcon.litColor
            }
        }

        BarDetail {
            anchors.verticalCenter: parent.verticalCenter
            look: root.look
            expanded: root.titleShown

            Row {
                spacing: root.look.spaceXS

                BarText {
                    anchors.verticalCenter: parent.verticalCenter
                    look: root.look
                    text: root.meetings.next?.summary ?? ""
                    width: Math.min(implicitWidth, root.conf.titleWidth * root.look.pillScale)
                    wrapMode: Text.NoWrap
                    tone: "quiet"
                }

                BarDot {
                    anchors.verticalCenter: parent.verticalCenter
                    look: root.look
                }
            }
        }

        BarText {
            anchors.verticalCenter: parent.verticalCenter
            look: root.look
            text: root.meetings.countdown
            tone: root.meetings.soon ? "attention" : "normal"
        }
    }
}
