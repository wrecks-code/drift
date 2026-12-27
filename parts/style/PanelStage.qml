import QtQuick
import "../../kit/qs"

// A panel over a darkened desktop as the rows below set them: colour, opacity, corners, shadow and
// darkening, all from the values every surface reads.
Backdrop {
    id: stage

    Rectangle {
        anchors.fill: parent
        color: Colours.scrim
        opacity: DriftSettings.dim
    }
    SamplePanel {
        anchors.centerIn: parent
        width: Math.min(implicitWidth, parent.width - 2 * Sizes.spaceXL)
    }
}
