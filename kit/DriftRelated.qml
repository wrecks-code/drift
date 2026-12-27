import QtQuick
import "qs"

// A page's "Related" card as one quiet line of links at its end: the target pages' icons
// and names, `links` being the card's DriftLinks (DriftPage, three at most). What a link says of its
// target is its tooltip.
Flow {
    id: related

    property var links: []

    x: Ui.spaceS
    width: (parent?.width ?? 0) - 2 * Ui.spaceS
    spacing: Ui.spaceXS

    DriftLabel {
        height: Sizes.buttonM
        verticalAlignment: Text.AlignVCenter
        rightPadding: Ui.spaceXS
        text: "See also"
        font.pixelSize: Ui.textS
        color: Ui.surfaceVariantText
    }

    Repeater {
        model: related.links

        delegate: Item {
            id: link
            required property var modelData
            readonly property string to: modelData.to
            objectName: "related-" + to
            width: Math.min(words.implicitWidth + 2 * Ui.spaceS, related.width)
            height: Sizes.buttonM
            activeFocusOnTab: true
            Accessible.role: Accessible.Link
            Accessible.name: modelData.text
            Accessible.description: modelData.description
            Keys.onPressed: event => {
                if (Press.activates(event)) {
                    link.modelData.clicked(true);
                    event.accepted = true;
                }
            }

            StateLayer {
                radius: Ui.pill(height)
                hovered: area.containsMouse
                pressed: area.pressed
            }
            Row {
                id: words
                x: Ui.spaceS
                height: parent.height
                spacing: Ui.spaceXS

                DriftIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: link.modelData.iconName
                    size: Ui.iconS
                    color: Ui.surfaceVariantText
                }
                DriftLabel {
                    anchors.verticalCenter: parent.verticalCenter
                    text: link.modelData.text
                    font.pixelSize: Ui.textS
                }
            }
            MouseArea {
                id: area
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: link.modelData.clicked(false)
            }
            DriftTip {
                shown: (area.containsMouse || link.activeFocus) && text !== ""
                text: link.modelData.description
            }
            FocusRing {
                inside: true
                radius: Ui.pill(link.height)
            }
        }
    }
}
