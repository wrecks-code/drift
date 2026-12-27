import QtQuick
import "kit/motion"
import "kit/motion/motion.js" as M
import "kit/qs"

// Window count as dots under a dock icon (up to three); the focused app's first dot stretches into
// a pill. Each dot comes and goes with Drift's motion: it grows from nothing and fades, as
// the bar's workspace dots do; with "Reduce motion" it only fades, at its full size.
Item {
    id: dots

    property int count: 0
    property bool focused: false
    property var cfg: ({})
    readonly property real gap: Sizes.spaceXS

    // Placed by hand, not by a Row: a Row lays out only in a window, and a dot's width changes every frame.
    implicitWidth: d0.width + d1.width + d2.width
    implicitHeight: Sizes.spaceSM

    component Dot: Item {
        id: slot
        required property int index
        // size-exempt: a window dot and the focused one's pill, the dock's own marks
        property real full: dots.focused && index === 0 ? 18 : 6
        Behavior on full {
            NumberAnimation {
                duration: M.moveMs(dots.cfg)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: M.microCurve(dots.cfg)
            }
        }
        readonly property alias appear: ap
        Appear {
            id: ap
            shown: slot.index < dots.count
            cfg: dots.cfg
        }
        visible: ap.present
        width: (full + (index > 0 ? dots.gap : 0)) * ap.room
        height: dots.implicitHeight
        Rectangle {
            x: slot.index > 0 ? dots.gap * ap.room : 0
            width: slot.full * ap.room
            height: parent.height
            radius: Sizes.pill(height)
            color: Colours.text
            opacity: ap.o
        }
    }

    Dot {
        id: d0
        index: 0
    }
    Dot {
        id: d1
        index: 1
        x: d0.width
    }
    Dot {
        id: d2
        index: 2
        x: d0.width + d1.width
    }
}
