import QtQuick
import "../../kit/qs"

// The top of a Quick Settings page: back to the tiles, the page's name, and an optional button
// on the right (Turn on / Turn off).
Item {
    id: head

    property string title: ""
    property string action: ""

    signal back
    signal acted

    width: parent ? parent.width : 0
    height: Sizes.controlS

    BackButton {
        id: backButton
        onClicked: head.back()
    }

    PopoutText {
        role: "title"
        x: backButton.width + Sizes.spaceS
        width: (actionButton.visible ? actionButton.x : head.width) - x - Sizes.spaceS
        anchors.verticalCenter: parent.verticalCenter
        elide: Text.ElideRight
        text: head.title
    }

    PillButton {
        id: actionButton
        visible: head.action !== ""
        x: head.width - width
        anchors.verticalCenter: parent.verticalCenter
        text: head.action
        onClicked: head.acted()
    }
}
