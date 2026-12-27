import QtQuick
import "qs"

// A text field: an outlined box with the label above it and a hint below. Enter or leaving the
// field ends the edit (editingFinished).
Column {
    id: f

    property alias text: box.text
    // The text input itself, for a page that puts the cursor in it (DriftAppSearch).
    readonly property alias input: box.input
    property string label: ""
    // The settings row it belongs to: a dot follows the label while its value is changed.
    property var row: null
    property string description: ""
    property string placeholderText: ""
    property string iconName: ""
    property bool error: false
    property bool outlined: true
    property alias validator: box.validator
    property alias maximumLength: box.maximumLength
    // DriftInput's kind: "secret" shows dots, with an eye to show the text.
    property alias kind: box.kind
    property real rightAccessoryWidth: 0
    // Accessories (a reset button) are placed over the box by the row that holds the field.
    default property alias accessories: box.accessories
    signal textEdited
    signal editingFinished
    signal accepted
    // Every key before the text sees it (DriftInput); set `event.accepted` to take it.
    signal keyPressed(var event)

    width: 200
    spacing: Ui.spaceXS
    opacity: enabled ? 1 : Ui.disabledLevel

    Item {
        visible: f.label !== ""
        width: parent.width
        height: name.height

        Text {
            id: name
            width: parent.width - Ui.spaceL
            text: f.label
            color: Ui.surfaceText
            font.family: Ui.fontFamily
            font.pixelSize: Ui.textM
            font.weight: Ui.fontWeightMedium
            renderType: Text.NativeRendering
            wrapMode: Text.WordWrap
        }
        ChangedMark {
            visible: f.row?.modified ?? false
            row: f.row ?? ({ resetShown: false })
            x: Math.ceil(name.contentWidth) + Ui.spaceS
            y: Math.round((name.height / Math.max(1, name.lineCount) - height) / 2)
        }
    }

    // The box is the shared field (kit/qs/DriftInput.qml); the column only adds its label and hint.
    DriftInput {
        id: box
        width: parent.width
        // The column dims label, box and hint together.
        opacity: 1
        iconName: f.iconName
        error: f.error
        placeholderText: f.placeholderText
        accessibleName: f.label || f.placeholderText
        trailing: f.rightAccessoryWidth
        onTextEdited: f.textEdited()
        onEditingFinished: f.editingFinished()
        onAccepted: f.accepted()
        onKeyPressed: event => {
            f.keyPressed(event);
            if (event.accepted)
                return;
            if (event.key === Qt.Key_Escape) {
                box.input.focus = false;
                event.accepted = true;
            }
        }
    }

    Text {
        visible: f.description !== ""
        width: parent.width
        text: f.description
        color: f.error ? Ui.error : Ui.surfaceVariantText
        font.family: Ui.fontFamily
        font.pixelSize: Ui.textS
        renderType: Text.NativeRendering
        wrapMode: Text.WordWrap
    }
}
