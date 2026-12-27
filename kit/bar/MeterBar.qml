import QtQuick
import "../qs/palette.js" as P
import "../qs"

// Thin meter (Disk Space, VRAM): faint track, filled from the left, or from the bottom when vertical.
Item {
    property real fraction: 0
    property bool vertical: false
    property color fillColor: P.roles.on_surface
    property color trackColor: Qt.alpha(fillColor, P.states.track)
    readonly property real f: Math.max(0, Math.min(1, fraction))

    Rectangle {
        anchors.fill: parent
        radius: Sizes.pill(Math.min(width, height))
        color: parent.trackColor
    }

    Rectangle {
        x: 0
        y: parent.vertical ? parent.height - height : 0
        width: parent.vertical ? parent.width : Math.round(parent.width * parent.f)
        height: parent.vertical ? Math.round(parent.height * parent.f) : parent.height
        radius: Sizes.pill(Math.min(parent.width, parent.height))
        color: parent.fillColor
    }
}
