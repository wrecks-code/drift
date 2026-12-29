import QtQuick
import Quickshell.Widgets
import "../../kit/qs"
import "../../kit/motion/motion.js" as M

// Somebody in the call: the picture, or the first letter of the name; a ring around it while they
// talk. The ring lies inside `size`, so nobody moves when it comes.
Item {
    id: face

    property var person: ({})
    property real size: Sizes.controlM
    property color ink: Colours.text
    property color back: Colours.surfaceHighest
    readonly property bool talking: person.talking === true
    readonly property real ring: Math.max(2, Math.round(size / 14))
    readonly property real inset: ring + Math.floor(ring / 2)

    implicitWidth: size
    implicitHeight: size

    ClippingRectangle {
        anchors.fill: parent
        anchors.margins: face.inset
        radius: Sizes.circle(height)
        color: face.back

        AppIcon {
            anchors.centerIn: parent
            visible: picture.status !== Image.Ready
            size: parent.height
            name: face.person.name ?? ""
            color: face.ink
        }
        Image {
            id: picture
            anchors.fill: parent
            source: face.person.avatar ?? ""
            sourceSize.width: 128
            sourceSize.height: 128
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            mipmap: true
        }
    }
    Rectangle {
        anchors.fill: parent
        radius: Sizes.circle(height)
        color: "transparent"
        border.width: face.ring
        border.color: face.ink
        opacity: face.talking ? 1 : 0

        Behavior on opacity {
            NumberAnimation {
                duration: M.moveMs(DriftSettings.motion)
            }
        }
    }
}
