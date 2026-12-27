import QtQuick
import "../../kit/qs"
import "worktime.js" as W

// drift · Work Time's popout: what the workday needs, by importance. The headline is the time left
// (or the overtime) and when the day ends at this rate; below it the rows that have something to
// say: the break, the time worked, the status when it is not the normal one (worktime.js day()).
// Only shows, changes no file.
PopoutColumn {
    id: popout

    property var look: ({})
    property var v: ({})
    property real nowSec: Date.now() / 1000

    readonly property var day: W.day(v, nowSec, look)


    Item {
        width: popout.width
        height: Math.max(headline.implicitHeight, note.implicitHeight)

        PopoutText {
            font.features: { "tnum": 1 }
            elide: Text.ElideRight
            id: headline
            objectName: "headline"
            width: Math.min(implicitWidth, popout.width - note.implicitWidth - Sizes.spaceS)
            text: popout.day.headline.text
            role: W.role(popout.day.headline.tone)
            // The headline is the popout's answer, a size above the rows.
            font.pixelSize: Sizes.textL
        }
        PopoutText {
            font.features: { "tnum": 1 }
            elide: Text.ElideRight
            id: note
            objectName: "note"
            anchors.right: parent.right
            anchors.baseline: headline.baseline
            text: popout.day.headline.note
            role: "quiet"
        }
    }

    // Keyed: a row that comes or goes (a break, the status) fades instead of popping.
    KeyedColumn {
        objectName: "rows"
        width: popout.width
        gap: popout.spacing
        source: popout.day.rows
        key: r => r.key

        delegate: Component {
            PopoutValueRow {
                required property var modelData

                objectName: "row:" + modelData.key
                width: popout.width
                label: modelData.label
                labelRole: "quiet"
                value: modelData.value
                valueRole: W.role(modelData.tone)
            }
        }
    }
}
