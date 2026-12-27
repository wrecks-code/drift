import QtQuick
import "qs"

// A list with nothing in it, or nothing that matches: one muted line in the row's place,
// and, where there is a next step, `actionText` as the kit's button under it (`onClicked`, PillButton as in EmptyState). Not a note:
// nothing is wrong. The same look as the surfaces' EmptyState (an icon over one line).
// Pages use it for "No apps yet", "No matches" and the like.
DriftRow {
    id: root

    property string actionText: ""

    iconName: "inbox"
    iconInHeader: false

    textInHeader: false
    objectName: "driftEmpty"

    below: Column {
        width: parent.width
        padding: Ui.spaceS
        spacing: Ui.spaceS

        DriftIcon {
            anchors.horizontalCenter: parent.horizontalCenter
            name: root.iconName
            size: Ui.iconXL
            color: Ui.surfaceVariantText
            opacity: Ui.disabledLevel
        }
        DriftLabel {
            width: parent.width - 2 * parent.padding
            horizontalAlignment: Text.AlignHCenter
            text: root.text
            font.pixelSize: Ui.textS
            color: Ui.surfaceVariantText
            wrapMode: Text.WordWrap
        }

        PillButton {
            visible: root.actionText !== ""
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.actionText
            onClicked: root.clicked(false)
        }
    }
}
