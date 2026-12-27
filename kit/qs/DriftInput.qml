import QtQuick

// The one text field of every surface, popout and settings page; nothing else draws a
// TextInput (`drift lint`). A box on the panel: the card fill, a 1 px line at rest, the error colour
// at 2 px while `error`, and the kit's FocusRing with the keyboard in it.
//
// `kind`:
// - "plain": a rounded box (14 px corners), text as typed.
// - "search": a pill with a magnifier in front and a clear button once something is typed.
// - "secret": hidden text (•) with an eye at the end to show it.
//
// The keys: `keyPressed(event)` sees every key before the text does; set `event.accepted` to take
// one (Enter, Escape, the arrows of a list). Things of the owner's own (a count, a reset button)
// are its children, laid over the box: `trailing` keeps that much room free at the end, and
// `endInset` is where the field's own end button begins. `tall` and `textSize` size it (the
// launcher's search is the large one); `onPanel`: the field is the panel itself (panel fill, no
// line at rest), for a field that stands alone on the desktop.
FocusScope {
    id: f

    property string kind: "plain"
    property alias text: input.text
    readonly property alias input: input
    property string placeholderText: ""
    // The placeholder brighter: it names what Enter does (the launcher's picked favourite).
    property bool placeholderStrong: false
    property string iconName: kind === "search" ? "search" : ""
    property bool error: false
    // Digits that must not jump (a PIN, a code).
    property bool mono: false
    property bool onPanel: false
    property real tall: Sizes.controlL
    property real textSize: Sizes.textM
    property real iconSize: Sizes.iconM
    property int textWeight: Font.Normal
    property real trailing: 0
    property bool reveal: false
    property alias readOnly: input.readOnly
    property alias maximumLength: input.maximumLength
    property alias validator: input.validator
    property alias inputMethodHints: input.inputMethodHints
    property string accessibleName: placeholderText
    default property alias accessories: extras.data

    readonly property bool secret: kind === "secret"
    readonly property real pad: Math.round(tall * 0.3) // size-exempt: in proportion to the field's height
    readonly property real endInset: endButton.visible ? width - endButton.x : pad

    signal accepted
    signal textEdited
    signal editingFinished
    signal keyPressed(var event)

    // size-exempt: a field's width when nothing lays it out
    implicitWidth: 280
    implicitHeight: tall
    opacity: enabled ? 1 : Colours.disabledLevel

    Rectangle {
        id: box
        anchors.fill: parent
        radius: f.kind === "search" ? Sizes.pill(f.tall) : Sizes.radiusM
        color: f.onPanel ? Colours.panel : Colours.card
        border.width: f.error ? 2 : f.onPanel ? 0 : 1
        border.color: f.error ? Colours.error : Colours.outlineVariant

        MaterialIcon {
            id: lead
            visible: f.iconName !== ""
            x: f.pad
            anchors.verticalCenter: parent.verticalCenter
            name: f.iconName
            size: f.iconSize
            color: Colours.textSecondary
        }

        TextInput {
            id: input
            x: lead.visible ? lead.x + lead.width + Math.round(f.tall * 0.26) : f.pad
            width: Math.max(0, parent.width - x - f.endInset - f.trailing)
            anchors.verticalCenter: parent.verticalCenter
            focus: true
            clip: true
            selectByMouse: true
            echoMode: f.secret && !f.reveal ? TextInput.Password : TextInput.Normal
            color: Colours.text
            selectionColor: Colours.outlineVariant
            selectedTextColor: Colours.text
            font.family: f.mono ? Sizes.mono : Sizes.font
            font.pixelSize: f.textSize
            font.weight: f.textWeight
            Accessible.role: Accessible.EditableText
            Accessible.name: f.accessibleName
            Accessible.passwordEdit: f.secret && !f.reveal
            Keys.onPressed: event => f.keyPressed(event)
            onAccepted: f.accepted()
            onTextEdited: f.textEdited()
            onEditingFinished: f.editingFinished()

            Text {
                visible: input.text === "" && input.preeditText === ""
                width: input.width
                anchors.verticalCenter: parent.verticalCenter
                text: f.placeholderText
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: f.placeholderStrong ? Colours.textSecondary : Colours.textDisabled
                font.family: DriftSettings.font
                font.pixelSize: f.textSize
                font.weight: f.textWeight
            }
        }

        // The field's own end button: clear a search, show a secret.
        IconButton {
            id: endButton
            readonly property bool clears: f.kind === "search" && input.text !== "" && !input.readOnly
            visible: f.secret || clears
            height: Math.round(f.tall * 0.7)
            x: parent.width - width - Math.round(f.tall * 0.15)
            anchors.verticalCenter: parent.verticalCenter
            iconName: clears ? "close" : f.reveal ? "visibility_off" : "visibility"
            iconSize: f.iconSize
            iconColor: Colours.textSecondary
            text: clears ? "Clear" : f.reveal ? "Hide password" : "Show password"
            tipAlign: Qt.AlignRight
            onClicked: {
                if (endButton.clears) {
                    input.text = "";
                    f.textEdited();
                } else {
                    f.reveal = !f.reveal;
                }
                input.forceActiveFocus();
            }
        }

        Item {
            id: extras
            anchors.fill: parent
        }

        // Not on a field that is the panel itself (the launcher's search): it always has the keys.
        FocusRing {
            target: input
            field: true
            show: !f.onPanel
            radius: box.radius
        }
    }
}
