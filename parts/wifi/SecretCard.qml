import QtQuick
import "../../kit/qs"

// The Wi-Fi and VPN password prompt's card without its window (tests load it as it is): what asks,
// a field per secret (user name and password for WPA-Enterprise, what a VPN names), Cancel and
// Join (Sign in). A wrong password says so under the fields and shakes the card, as every prompt
// does (kit WrongAnswer). Enter joins, Escape cancels.
// `asker` is SecretAsk.qml.
PromptCard {
    id: card

    required property var asker
    // The window is the one on screen: take the keyboard when it opens.
    property bool focusOnShow: true
    readonly property alias inputs: inputs
    readonly property alias wrong: wrong
    readonly property bool moving: wrong.moving

    transform: Translate {
        x: wrong.nudge
    }

    iconName: asker.ask?.kind === "vpn" ? "vpn_key" : asker.ask?.kind === "eap" ? "badge" : "wifi_password"
    title: asker.title

    // { key: text } from the fields as they stand.
    function values() {
        const out = {};
        for (let i = 0; i < inputs.count; i++) {
            const f = inputs.itemAt(i);
            if (f)
                out[f.modelData.key] = f.text;
        }
        return out;
    }
    readonly property bool ready: {
        let _ = revision;
        return asker.valid(values());
    }
    // Bumped by every keystroke, so `ready` follows the fields.
    property int revision: 0

    function join() {
        asker.submit(values());
    }
    // The first empty field, else the last one.
    function focusFirst() {
        for (let i = 0; i < inputs.count; i++) {
            const f = inputs.itemAt(i);
            if (f && (f.text === "" || i === inputs.count - 1)) {
                f.input.forceActiveFocus();
                return;
            }
        }
    }

    Keys.onEscapePressed: asker.close()

    Connections {
        target: card.asker
        function onShownChanged() {
            if (card.asker.shown && card.focusOnShow)
                Qt.callLater(card.focusFirst);
            if (card.asker.shown && card.asker.wrong !== "")
                wrong.shake();
        }
        function onAskChanged() {
            if (card.asker.shown && card.asker.wrong !== "")
                wrong.shake();
        }
    }

    PopoutText {
        role: "quiet"
        width: card.innerWidth
        text: card.asker.intro
        wrapMode: Text.WordWrap
    }

    // model-exempt: the fields of the one request, fixed while it is asked, so a typed secret stays
    Repeater {
        id: inputs
        model: card.asker.fields

        delegate: DriftInput {
            id: field
            required property var modelData
            required property int index

            width: card.innerWidth
            kind: modelData.secret ? "secret" : "plain"
            error: card.asker.wrong !== ""
            text: modelData.value
            placeholderText: modelData.label
            onTextChanged: card.revision++
            onAccepted: {
                if (card.ready)
                    card.join();
                else if (field.index < inputs.count - 1)
                    inputs.itemAt(field.index + 1).input.forceActiveFocus();
            }
            onKeyPressed: ev => {
                if (ev.key === Qt.Key_Tab) {
                    inputs.itemAt((field.index + 1) % inputs.count).input.forceActiveFocus();
                    ev.accepted = true;
                }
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
            text: "Cancel"
            onClicked: card.asker.close()
        }
        PillButton {
            text: card.asker.ask?.kind === "eap" || card.asker.ask?.kind === "vpn" ? "Sign in" : "Join"
            on: true
            enabled: card.ready
            onClicked: card.join()
        }
    }
}
