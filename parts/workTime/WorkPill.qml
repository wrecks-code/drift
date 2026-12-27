import QtQuick
import "../../kit/bar"
import "../../kit/qs"
import "../../kit/motion"
import "../../kit/bar/duration.js" as Dur
import "worktime.js" as W

// drift · Work Time's pill: time left to today's target hours ("1h31m"), overtime after it ("+12m"),
// or the time worked, a cup with the break left during a break. Overtime and a break due within
// 30 min need the user: attention, the break with the cup (worktime.js). The icon is the short form;
// the time folds away (Settings → In the bar).
DriftReveal {
    id: root

    property var look: ({})
    property var conf: ({})
    property bool expanded: true
    property WorkDay day: null

    shown: day?.v.shown ?? false
    cfg: look.motion ?? ({})

    Row {
        spacing: 0

        FamilyIcon {
            id: workIcon
            look: root.look
            materialName: root.day.v.icon
            tone: root.day.tone
            anchors.verticalCenter: parent.verticalCenter

            Glyph {
                anchors.fill: parent
                kind: ({ coffee: "cafe", more_time: "overtime", timer: "timer" })[root.day.v.icon] ?? "clock"
                litColor: workIcon.litColor
            }
        }

        BarDetail {
            anchors.verticalCenter: parent.verticalCenter
            look: root.look
            expanded: root.expanded

            BarText {
                look: root.look
                leftPadding: root.look.spaceXS
                text: W.pillSign(root.day.v, root.conf.show) + Dur.short(W.pillMs(root.day.v, root.conf.show))
                tone: root.day.tone
            }
        }
    }
}
