import QtQuick
import "../../kit/bar"
import "../../kit/services"
import "date.js" as Dt
import "../../kit/bar/dates.js" as Dates

// drift · Date, drawn: the date, and the ISO week after a BarDot when shown. Host-free: settings as
// `conf`, the host's look as `look` (kit/qs/look.js); `dateText` is what the date reads (tests).
Row {
    id: root

    property var conf: ({})
    property var look: ({})
    readonly property alias dateText: day.text
    readonly property alias dateFont: day.font.family

    // The shown day; tests set it to a fixed date (that ends the binding).
    property date now: Now.minute
    property string tone: conf.muted === true ? "quiet" : "normal"

    spacing: look.pillGapS

    BarText {
        id: day
        look: root.look
        anchors.verticalCenter: parent.verticalCenter
        text: Dates.text(root.now, Dt.format(root.conf.format, root.conf.customFormat), root.look)
        tone: root.tone
    }
    BarDot {
        look: root.look
        visible: root.conf.showWeek === true
        anchors.verticalCenter: parent.verticalCenter
    }
    BarText {
        look: root.look
        visible: root.conf.showWeek === true
        anchors.verticalCenter: parent.verticalCenter
        text: Dt.week(root.now)
        tone: root.tone
    }
}
