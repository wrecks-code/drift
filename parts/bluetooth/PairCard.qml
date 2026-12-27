import QtQuick
import "../../kit/qs"
import "../../kit/services" as K

// The Bluetooth pairing prompt's card without its window (tests load it as it is): the device,
// what to do, the code to type on it or to compare (digits typed on the device are underlined),
// a field for a PIN or a code, and the buttons. A pairing that did not work (the device asks again)
// says so under them and shakes the card, as every prompt does (kit WrongAnswer). Enter says
// yes, Escape cancels. `asker` is PairAsk.qml.
PromptCard {
    id: card

    required property var asker
    // The window is the one on screen: take the keyboard when it opens.
    property bool focusOnShow: true
    readonly property alias input: answer.input
    readonly property bool ready: asker.valid(answer.text)
    readonly property alias wrong: wrong
    readonly property bool moving: wrong.moving

    transform: Translate {
        x: wrong.nudge
    }

    iconName: K.Bluetooth.iconName({
        icon: asker.ask?.icon ?? ""
    })
    title: asker.title

    function yes() {
        asker.submit(answer.text);
    }

    Keys.onEscapePressed: asker.close()
    Keys.onReturnPressed: if (card.ready)
        card.yes()

    Connections {
        target: card.asker
        function onShownChanged() {
            if (card.asker.shown) {
                answer.text = "";
                if (card.focusOnShow)
                    Qt.callLater(() => card.asker.field ? answer.input.forceActiveFocus() : card.forceActiveFocus());
                if (card.asker.wrong !== "")
                    wrong.shake();
            }
        }
        function onWrongChanged() {
            if (card.asker.shown && card.asker.wrong !== "")
                wrong.shake();
        }
    }

    PopoutText {
        role: "quiet"
        width: card.innerWidth
        text: card.asker.line
        wrapMode: Text.WordWrap
    }

    // The code: to type on the device (typed digits underlined) or to compare.
    Row {
        id: code
        objectName: "pairCode"
        visible: card.asker.code !== ""
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: Sizes.spaceXS
        readonly property bool counts: card.asker.ask?.kind === "show-passkey"

        // model-exempt: the digits of the one code, fixed while it is asked; a digit repeats, so it has no key
        Repeater {
            model: card.asker.code.split("")
            delegate: Item {
                id: digit
                required property string modelData
                required property int index
                // The index among the digits, without the space.
                readonly property int nth: index - (index > 3 ? 1 : 0)
                readonly property bool typed: code.counts && modelData !== " " && nth < card.asker.entered
                width: modelData === " " ? 14 : 30
                height: 52
                Text {
                    textFormat: Text.PlainText
                    anchors.centerIn: parent
                    text: digit.modelData
                    color: Colours.text
                    opacity: !code.counts || digit.typed ? 1 : Colours.quietLevel
                    font.family: Sizes.mono
                    font.pixelSize: Sizes.textXXL
                    font.weight: Font.Bold
                }
                Rectangle {
                    visible: digit.typed
                    width: 22
                    height: 3
                    radius: Sizes.pill(height)
                    color: Colours.text
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                }
            }
        }
    }

    DriftInput {
        id: answer
        visible: !!card.asker.field
        width: card.innerWidth
        mono: true
        error: card.asker.wrong !== ""
        placeholderText: card.asker.field?.label ?? ""
        maximumLength: card.asker.field?.key === "passkey" ? 6 : 16
        inputMethodHints: card.asker.field?.key === "passkey" ? Qt.ImhDigitsOnly : Qt.ImhNone
        onAccepted: if (card.ready)
            card.yes()
        onKeyPressed: ev => {
            if (ev.key === Qt.Key_Escape) {
                card.asker.close();
                ev.accepted = true;
            }
        }
    }

    WrongAnswer {
        id: wrong
        visible: text !== ""
        width: card.innerWidth
        bad: true
        text: card.asker.wrong
    }

    DialogButtons {
        PillButton {
            text: card.asker.noLabel
            onClicked: card.asker.refuse()
        }
        PillButton {
            visible: card.asker.yesLabel !== ""
            text: card.asker.yesLabel
            on: true
            enabled: card.ready
            onClicked: card.yes()
        }
    }
}
