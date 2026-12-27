import QtQuick
import Quickshell.Widgets
import "../../kit/qs"

// The stand-in desktop behind a sample panel.
ClippingRectangle {
    radius: Ui.radiusS
    color: Ui.surfaceContainerLowest

    Image {
        anchors.fill: parent
        source: "wallpaper.svg"
        sourceSize: Qt.size(width, height)
        fillMode: Image.PreserveAspectCrop
    }
}
