import QtQuick
import "qs"

// A muted note with an icon, in a settings row card. `kind` ("info", "warning", "error") picks the
// icon, so a page names the state, not an icon; `iconName` is for a note about one thing
// (a monitor, a key), "" for none.
DriftRow {
    id: root

    textInHeader: false
    property string kind: "info"
    iconName: ({ info: "info", warning: "warning", error: "error" })[kind] ?? "info"
    iconInHeader: false

    below: Row {
        id: line
        width: parent.width
        padding: Ui.spaceS
        spacing: Ui.spaceS

        DriftIcon {
            id: noteIcon
            visible: root.iconName !== ""
            name: root.iconName
            size: Ui.iconS
            color: root.kind === "error" ? Ui.error : Ui.surfaceVariantText
            anchors.verticalCenter: parent.verticalCenter
        }

        DriftLabel {
            width: noteIcon.visible ? line.width - 2 * line.padding - line.spacing - Ui.iconS : line.width - 2 * line.padding
            text: root.text
            font.pixelSize: Ui.textS
            color: Ui.surfaceVariantText
            anchors.verticalCenter: parent.verticalCenter
        }
    }
}
