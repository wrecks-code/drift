import QtQuick
import "../motion/motion.js" as M

// The one slider's drawing: a rail, the part up to `value` (0..1) filled and, where the
// value can be moved, a round handle that grows while held. The settings rows (DriftSliderRow),
// Quick Settings (QuickSlider) and the OSD's meter (`handle: false`, `thick: 4`) draw with it; the
// owner takes the pointer and the keys. `dim` (muted, off) makes fill and handle faint: the owner
// says it in words as well. `follow` lets the fill glide to a value set from outside (the OSD).
Item {
    id: t

    property real value: 0
    property bool handle: true
    property real thick: Sizes.meter
    property bool dim: false
    property bool pressed: false
    property bool focused: false
    property bool follow: false
    // The motion settings (drift · Appearance); the OSD hands in its own copy.
    property var cfg: DriftSettings.motion

    readonly property real f: Math.max(0, Math.min(1, value))
    readonly property real d: pressed ? Sizes.knobPressed : Sizes.knob

    implicitHeight: handle ? Sizes.knobPressed : thick

    Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        height: t.thick
        radius: Sizes.pill(t.thick)
        color: Qt.alpha(Colours.text, Colours.trackLevel)
    }
    Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        width: t.handle ? Math.max(t.thick, knob.x + knob.width / 2) : parent.width * t.f
        height: t.thick
        radius: Sizes.pill(t.thick)
        color: Colours.text
        opacity: t.dim ? Colours.disabledLevel : 1
        Behavior on width {
            enabled: t.follow
            NumberAnimation {
                duration: M.moveMs(t.cfg)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: M.sizeCurve(t.cfg)
            }
        }
    }
    Rectangle {
        id: knob
        visible: t.handle
        width: t.d
        height: t.d
        radius: Sizes.circle(t.d)
        x: t.f * (parent.width - t.d)
        anchors.verticalCenter: parent.verticalCenter
        color: Colours.text
        opacity: t.dim ? Colours.disabledLevel : 1
        Behavior on width {
            NumberAnimation {
                duration: M.moveMs(t.cfg)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: M.sizeCurve(t.cfg)
            }
        }
    }
    // The keyboard is on it: the ring around the handle.
    Item {
        x: knob.x
        width: knob.width
        height: knob.height
        anchors.verticalCenter: parent.verticalCenter
        FocusRing {
            active: t.handle && t.focused
            radius: Sizes.circle(knob.width)
        }
    }
}
