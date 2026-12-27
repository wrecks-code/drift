import QtQuick
import Quickshell.Widgets

// A panel that stands alone: Drift's panel fill, the large corner, the panel inset, clicks
// kept inside (the window around it closes on a click outside). With `title` (and `iconName`, or
// `iconSource` for an app's own icon) a heading row in the "panel" role; then the children in a
// column, `innerWidth` wide. A surface with a layout of its own lays it under its content as the
// background: `PanelCard { anchors.fill: parent }`. PromptCard is one at a prompt's width.
Item {
    id: card

    property string iconName: ""
    property url iconSource: ""
    property bool iconFilled: false
    property string title: ""
    property real pad: Sizes.panelPad
    property alias spacing: col.spacing
    default property alias content: col.data
    readonly property real innerWidth: width - 2 * pad
    signal pressedInside

    implicitHeight: col.implicitHeight + 2 * pad

    Rectangle {
        anchors.fill: parent
        radius: Sizes.radiusXL
        color: DriftSettings.panel
    }

    MouseArea {
        anchors.fill: parent
        onPressed: card.pressedInside()
    }

    Column {
        id: col
        x: card.pad
        y: card.pad
        width: card.innerWidth
        spacing: Sizes.spaceL

        Row {
            id: head
            visible: card.title !== ""
            width: parent.width
            spacing: Sizes.spaceM

            Item {
                id: mark
                visible: card.iconName !== "" || card.iconSource != ""
                width: Sizes.iconXL
                height: Sizes.iconXL
                anchors.verticalCenter: parent.verticalCenter
                IconImage {
                    id: picture
                    anchors.fill: parent
                    source: card.iconSource
                    visible: card.iconSource != "" && status === Image.Ready
                }
                MaterialIcon {
                    anchors.centerIn: parent
                    visible: !picture.visible
                    name: card.iconName
                    size: Sizes.iconXL
                    filled: card.iconFilled
                }
            }
            PopoutText {
                role: "panel"
                width: parent.width - (mark.visible ? mark.width + head.spacing : 0)
                anchors.verticalCenter: parent.verticalCenter
                text: card.title
                wrapMode: Text.Wrap
            }
        }
    }
}
