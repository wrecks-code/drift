import QtQuick
import "qs"
import "motion/motion.js" as M

// A switch: the knob sits right and shows a check when on, left and empty when off, so the
// state reads without colour.
Item {
    id: t

    property bool checked: false
    property bool toggling: false
    property string text: ""
    // drift · Appearance's motion; a test hands in its own.
    property var motion: Ui.motion
    readonly property real knobX: knob.x
    signal toggled(bool checked)

    width: Sizes.toggleWidth
    height: Sizes.toggleHeight
    opacity: enabled ? 1 : Ui.disabledLevel
    activeFocusOnTab: enabled
    Accessible.role: Accessible.CheckBox
    Accessible.checkable: true
    Accessible.checked: checked
    Accessible.name: text
    Keys.onPressed: event => {
        if (Press.activates(event)) {
            t.toggled(!t.checked);
            event.accepted = true;
        }
    }

    Rectangle {
        id: track
        anchors.fill: parent
        radius: Ui.pill(height)
        color: t.checked ? Ui.primary : Ui.surfaceContainerHighest
        border.width: t.checked ? 0 : 2
        border.color: Ui.outline
        Behavior on color {
            ColorAnimation {
                duration: M.microMs(t.motion)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: M.microCurve(t.motion)
            }
        }

        Rectangle {
            id: knob
            readonly property real d: t.checked || area.pressed ? Sizes.toggleKnobOn : Sizes.toggleKnob
            width: d
            height: d
            radius: Ui.circle(d)
            anchors.verticalCenter: parent.verticalCenter
            x: t.checked ? parent.width - d - (parent.height - Sizes.toggleKnobOn) / 2 : (parent.height - d) / 2
            color: t.checked ? Ui.onPrimary : Ui.outline
            Behavior on x {
                NumberAnimation {
                    duration: M.moveMs(t.motion)
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: M.microCurve(t.motion)
                }
            }

            DriftIcon {
                anchors.centerIn: parent
                visible: t.checked
                name: "check"
                size: Ui.iconS
                color: Ui.primary
            }
        }
    }

    FocusRing {
        radius: Ui.pill(t.height)
    }

    MouseArea {
        id: area
        anchors.fill: parent
        enabled: t.enabled && !t.toggling
        cursorShape: Qt.PointingHandCursor
        onClicked: t.toggled(!t.checked)
    }
}
