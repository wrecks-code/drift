import QtQuick
import "qs"

// A text field the width of the row, its label above and description below (or `error`, in red);
// a reset button in the field while the value differs from the default and the row is in use.
DriftRow {
    id: root

    property alias value: field.text
    property alias placeholderText: field.placeholderText
    // What is wrong with what was typed, one line under the field in place of the description
    //; "" when it is fine.
    property string error: ""
    property alias validator: field.validator
    property alias maximumLength: field.maximumLength
    property alias kind: field.kind
    // The user's change, when the field is left or Enter pressed: the one signal every value row
    // has. `accepted`: Enter alone, for a row whose Enter runs an action (save, add).
    signal edited(string value)
    signal accepted(string value)
    // A key in the field before the text sees it (DriftTimeRow's steps).
    signal keyPressed(var event)
    // A button at the field's end that picks the value elsewhere (DriftFolderRow's chooser):
    // its icon, or "" for none; `pickRequested` when it is pressed.
    property string pickIcon: ""
    property string pickTip: ""
    signal pickRequested

    resetInHeader: false
    textInHeader: false

    below: DriftField {
        id: field
        width: parent.width
        label: root.text
        row: root
        description: root.error !== "" ? root.error : root.description
        error: root.error !== ""
        rightAccessoryWidth: (resetButton.visible ? resetButton.width : 0) + (pickButton.visible ? pickButton.width : 0)
        enabled: root.enabled
        onEditingFinished: root.edited(text)
        onAccepted: root.accepted(text)
        onKeyPressed: event => root.keyPressed(event)

        DriftFieldReset {
            id: resetButton
            row: root
        }
        DriftIconButton {
            id: pickButton
            objectName: "pickButton"
            visible: root.pickIcon !== ""
            anchors.right: resetButton.visible ? resetButton.left : parent.right
            anchors.rightMargin: Ui.spaceXS
            anchors.verticalCenter: parent.verticalCenter
            buttonSize: Sizes.buttonM
            iconName: root.pickIcon
            text: root.pickTip
            onClicked: root.pickRequested()
        }
    }
}
