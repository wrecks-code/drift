import QtQuick
import "../../kit/bar"
import "../../kit/services"
import "time.js" as T
import "../../kit/bar/clock.js" as Clock

// drift · Time, drawn: the pill content of the bar widget. It imports no qs.* module and gets
// the bar's look through `look`, so it can be tested in a bare host.
Item {
    id: root

    // DS.read(<stored settings>, defaults.js), done by the host.
    property var conf: ({})
    // Host look (keys in kit/qs/look.js).
    property var look: ({})

    readonly property bool seconds: conf.showSeconds === true

    // The shown time; tests set it to a fixed date (that ends the binding).
    property date now: seconds ? Now.second : Now.minute
    // In the format of Region & Location (look.timeFormat), the seconds are the widget's own.
    readonly property string text: Clock.time(now, look, seconds)
    readonly property var parts: T.split(text)

    // The pivot (the colon) is the pill's centre, and so the screen centre, in any font:
    // the sides are laid out from it, not from the text's own width.
    readonly property string widestDigit: {
        let best = "0";
        for (const d of "0123456789")
            if (fm.advanceWidth(d) > fm.advanceWidth(best))
                best = d;
        return best;
    }
    readonly property var slot: T.slots({
        left: leftPart.implicitWidth,
        right: rightPart.implicitWidth,
        pivot: pivotPart.implicitWidth,
        leftWidest: fm.advanceWidth(T.widest(parts.left, widestDigit)),
        rightWidest: fm.advanceWidth(T.widest(parts.right, widestDigit)),
        pivotWidest: fm.advanceWidth(T.widest(parts.pivot, widestDigit))
    })
    readonly property real pivotX: slot.side

    implicitWidth: 2 * slot.side + slot.pivot
    implicitHeight: pivotPart.implicitHeight

    // The seconds tick only while a pill shows them (kit/services/Now.qml).
    ServiceRef {
        service: Now
        active: root.seconds
    }

    // The time is the one bold text in the bar (docs/WIDGETS.md): BarText's `clock`.
    component TimeLabel: BarText {
        look: root.look
        clock: true
        wrapMode: Text.NoWrap
        anchors.verticalCenter: parent.verticalCenter
        // Only keeps the digits from wobbling inside their side where the font has tabular
        // figures; the centring doesn't depend on it.
        font.features: { "tnum": 1 }
    }

    FontMetrics {
        id: fm
        font: pivotPart.font
    }

    TimeLabel {
        id: leftPart
        objectName: "left"
        x: root.pivotX - implicitWidth
        text: root.parts.left
    }

    TimeLabel {
        id: pivotPart
        objectName: "pivot"
        x: root.pivotX + (root.slot.pivot - implicitWidth) / 2
        text: root.parts.pivot
    }

    TimeLabel {
        id: rightPart
        objectName: "right"
        x: root.pivotX + root.slot.pivot
        text: root.parts.right
    }
}
