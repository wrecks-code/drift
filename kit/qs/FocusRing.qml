import QtQuick

// Where the keyboard is: one ring, one width and one colour in both families, around a
// control while it has the focus, unless a press of the pointer gave it (like the web's
// :focus-visible). Hover keeps its fill; the focus never looks like hover. The last child of the
// control: `FocusRing { radius: parent.radius }` (`parent: control` where a default property
// would take it elsewhere). `inside` draws it within the control's edge,
// for rows that sit edge to edge in a list (an outer ring would cover the next row); else it
// stands Ui.focusRingOffset outside. `active` defaults to the control's activeFocus; `show` is
// an extra condition (only on the chosen segment).
Item {
    id: ring

    property Item target: parent
    property bool active: target?.activeFocus ?? false
    property bool show: true
    property bool inside: false
    // A text field shows where the keyboard types however it got the focus (a click too).
    property bool field: false
    property real radius: 0
    property real topLeftRadius: radius
    property real topRightRadius: radius
    property real bottomLeftRadius: radius
    property real bottomRightRadius: radius
    readonly property bool shown: frame.visible
    // Set by a press on the control; cleared when it loses the focus, or when the press ends
    // without giving it the focus.
    property bool byPointer: false
    readonly property real out: inside ? 0 : Ui.focusRingOffset + Ui.focusRingWidth

    anchors.fill: parent
    z: 10
    onActiveChanged: if (!active) byPointer = false

    PointHandler {
        acceptedButtons: Qt.AllButtons
        onActiveChanged: {
            if (active)
                ring.byPointer = true;
            else
                Qt.callLater(() => {
                    if (!ring.active)
                        ring.byPointer = false;
                });
        }
    }

    Rectangle {
        id: frame
        objectName: "focusRing"
        visible: ring.show && ring.active && (ring.field || !ring.byPointer)
        anchors.fill: parent
        anchors.margins: -ring.out
        topLeftRadius: ring.topLeftRadius > 0 ? ring.topLeftRadius + ring.out : 0
        topRightRadius: ring.topRightRadius > 0 ? ring.topRightRadius + ring.out : 0
        bottomLeftRadius: ring.bottomLeftRadius > 0 ? ring.bottomLeftRadius + ring.out : 0
        bottomRightRadius: ring.bottomRightRadius > 0 ? ring.bottomRightRadius + ring.out : 0
        color: "transparent"
        border.width: Ui.focusRingWidth
        border.color: Ui.primary
    }
}
