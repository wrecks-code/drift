import QtQuick
import "qs"

// The reset button inside a settings row's text field (DriftFieldRow, DriftList): its room is there
// while `row` differs from its default, the button shows while the row is in use (DriftRow).
DriftIconButton {
    required property var row
    anchors.right: parent.right
    anchors.rightMargin: Ui.spaceXS
    anchors.verticalCenter: parent.verticalCenter
    buttonSize: Sizes.buttonM
    iconName: "restart_alt"
    text: "Reset to default"
    visible: row.modified
    opacity: row.resetShown ? 1 : 0
    onClicked: row.resetRequested()
}
