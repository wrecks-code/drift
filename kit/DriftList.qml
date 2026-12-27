import QtQuick
import "qs"
import "qs/settings.js" as DS

// A list setting of the page: a field that adds what is typed (Enter or leaving it), and the
// entries below it as chips, each with a remove button. An entry may hold a comma; the store gets
// a JSON array (comma older text reads too). Inside a list of its own (a workspace block's
// names) there is no page key: give `value` and take `edited`.
DriftRow {
    id: root
    property var page: null
    property string key: ""
    property alias placeholderText: field.placeholderText
    property var value: page && key !== "" ? page.v(key) : []
    readonly property var entries: DS.list(value)
    // The user's change: the whole list after it.
    signal edited(var value)

    width: parent ? parent.width : 0
    resets: page ? page.resets : null
    resetKeys: page && key !== "" ? [key] : []
    resetInHeader: false
    textInHeader: false
    onEdited: v => {
        if (page && key !== "")
            page.set(key, v);
    }

    function add(typed) {
        const s = String(typed).trim();
        if (s !== "" && entries.indexOf(s) === -1)
            edited(entries.concat([s]));
    }
    function removeAt(i) {
        edited(entries.filter((e, j) => j !== i));
    }

    below: Column {
        width: parent.width
        spacing: Ui.spaceS

        DriftField {
            id: field
            width: parent.width
            label: root.text
            row: root
            description: root.description
            rightAccessoryWidth: resetButton.visible ? resetButton.width : 0
            enabled: root.enabled
            onEditingFinished: {
                root.add(text);
                text = "";
            }

            DriftFieldReset {
                id: resetButton
                row: root
            }
        }

        Flow {
            width: parent.width
            spacing: Ui.spaceXS
            visible: root.entries.length > 0

            Repeater {
                model: root.entries

                delegate: Rectangle {
                    id: chip
                    required property var modelData
                    required property int index
                    height: Sizes.buttonM
                    width: Math.min(chipRow.implicitWidth + Ui.spaceM + Ui.spaceXS, root.width)
                    radius: Ui.pill(height)
                    color: Ui.surfaceContainerHighest

                    Row {
                        id: chipRow
                        x: Ui.spaceM
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Ui.spaceXXS

                        DriftLabel {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.min(implicitWidth, root.width - 3 * Ui.spaceM - Ui.iconL)
                            text: String(chip.modelData)
                            wrapMode: Text.NoWrap
                        }
                        DriftIconButton {
                            anchors.verticalCenter: parent.verticalCenter
                            buttonSize: Ui.iconL
                            iconSize: Ui.iconS
                            iconName: "close"
                            text: "Remove " + chip.modelData
                            onClicked: root.removeAt(chip.index)
                        }
                    }
                }
            }
        }
    }
}
