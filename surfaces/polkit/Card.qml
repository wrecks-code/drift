import QtQuick
import Quickshell
import "kit/qs"
import "kit/motion"

// The password dialog's card without its window (tests load it as it is): what asks in plain
// words, the password field, Cancel / Authenticate, and a fold-out with the details (action id,
// program, who). A wrong password shakes the card and says so in words. `request` is PolkitState.qml.
PromptCard {
    id: card

    required property var request  // undefined while the window has no request yet
    // The window is the one on screen: take the keyboard when it opens.
    property bool focusOnShow: true
    property bool details: false
    // The shake after a wrong answer: the window repaints while it runs.
    readonly property bool moving: wrong.moving
    readonly property alias field: answer.input
    readonly property alias status: wrong.text
    readonly property alias detailRows: detailRows
    readonly property alias link: link
    readonly property var flow: request?.flow
    readonly property var info: request?.info
    readonly property bool several: (flow?.identities?.length ?? 0) > 1

    function accept() {
        if (card.request?.submit(answer.text))
            answer.text = "";
    }

    function keyDown(key, modifiers) {
        if (key === Qt.Key_Escape) {
            card.request?.close("Escape");
            return true;
        }
        if (key === Qt.Key_Return || key === Qt.Key_Enter) {
            accept();
            return true;
        }
        return false;
    }

    Keys.onPressed: ev => ev.accepted = card.keyDown(ev.key, ev.modifiers)

    // Escape ends the request whatever holds the focus in this window: not only the field.
    Shortcut {
        sequences: ["Escape"]
        context: Qt.WindowShortcut
        enabled: card.request?.mapped ?? false
        onActivated: card.request.close("Escape")
    }

    Connections {
        id: link
        target: card.request ?? null
        enabled: card.request != null
        function onOpened() {
            answer.text = "";
            card.details = false;
            if (card.focusOnShow)
                answer.input.forceActiveFocus();
        }
        // Leaving (Escape, Cancel, done): what was typed goes with it.
        function onShownChanged() {
            if (!card.request?.shown)
                answer.text = "";
            else if (card.focusOnShow)
                answer.input.forceActiveFocus();
        }
        function onFailed() {
            answer.text = "";
            wrong.shake();
        }
    }

    transform: Translate {
        x: wrong.nudge
    }

    // What asks, in its words (the app's own icon if it sends one), and whose password it wants.
    iconName: "lock"
    iconFilled: true
    iconSource: card.info?.icon ? IconFiles.path(card.info.icon) : ""
    title: card.info?.message ?? ""
    onPressedInside: answer.input.forceActiveFocus()

    Column {
        id: body
        width: parent.width
        spacing: Sizes.spaceL

        PopoutText {
            role: "quiet"
            width: parent.width
            text: card.info?.who ? "Enter the password for " + card.info.who + " to allow it." : "Enter your password to allow it."
            wrapMode: Text.Wrap
        }

        // The answer PAM asks for (the password, or a second factor).
        DriftInput {
            id: answer
            width: parent.width
            kind: card.flow?.responseVisible ? "plain" : "secret"
            iconName: card.request?.checking ? "hourglass_top" : "key"
            error: (card.request?.wrong ?? 0) > 0 && !card.request?.checking
            readOnly: card.request?.checking ?? false
            placeholderText: (card.flow?.inputPrompt ?? "").replace(/:\s*$/, "") || "Password"
            onKeyPressed: ev => ev.accepted = card.keyDown(ev.key, ev.modifiers)
        }

        // What the last answer did, in words (never by colour alone): the kit's wrong-answer line.
        WrongAnswer {
            id: wrong
            width: parent.width
            bad: text !== "" && !card.request?.checking && ((card.request?.wrong ?? 0) > 0 || (card.request?.notice ?? "") !== "" || card.flow?.supplementaryIsError === true)
            text: {
                const r = card.request;
                if (!r)
                    return "";
                if (r.checking)
                    return r.waiting ? "Waiting for the system to ask…" : "Checking…";
                if (r.notice)
                    return r.notice;
                const extra = card.flow?.supplementaryMessage ?? "";
                if (r.wrong > 0)
                    return extra && card.flow?.supplementaryIsError ? extra : "Wrong password. Try again.";
                return extra;
            }
        }

        // Several identities may answer (other admins): pick one.
        Flow {
            width: parent.width
            spacing: Sizes.spaceS
            visible: card.several

            // model-exempt: the identities of the one request, fixed while it is asked
            Repeater {
                model: card.several ? card.flow.identities : []
                delegate: PillButton {
                    required property var modelData
                    text: card.request?.nameOf(modelData) ?? ""
                    on: modelData === card.flow?.selectedIdentity
                    onClicked: card.request?.pick(modelData)
                }
            }
        }

        // Details: the fold-out under the line, then the buttons (Fold: no overshoot, so the
        // dialog, centred every frame, does not bob).
        Fold {
            width: parent.width
            open: card.details
            cfg: DriftSettings.motion

            Column {
                id: foldOut
                width: parent.width
                spacing: Sizes.spaceSM

                // The labels' column: as wide as the widest of them, the values take the rest.
                readonly property real labelWidth: Math.max(...Array.from({ length: detailRows.count }, (_, i) => detailRows.itemAt(i)?.label.implicitWidth ?? 0), 0)

                // model-exempt: the details of the one request, fixed while it is asked
                Repeater {
                    id: detailRows
                    model: [["Action", card.info?.actionId], ["Program", card.info?.program], ["As", card.info?.who]].filter(d => d[1])
                    delegate: Row {
                        id: detailRow
                        required property var modelData
                        readonly property alias label: label
                        spacing: Sizes.spaceM
                        Text {
                            id: label
                            textFormat: Text.PlainText
                            width: foldOut.labelWidth
                            text: modelData[0]
                            color: Colours.textSecondary
                            font.family: DriftSettings.font
                            font.pixelSize: Sizes.textS
                        }
                        Text {
                            textFormat: Text.PlainText
                            width: foldOut.width - foldOut.labelWidth - detailRow.spacing
                            text: modelData[1]
                            color: Colours.text
                            wrapMode: Text.WrapAnywhere
                            font.family: Sizes.mono
                            font.pixelSize: Sizes.textS
                        }
                    }
                }
            }
        }

        Item {
            width: parent.width
            height: Sizes.buttonL

            // A button for the keyboard too: Tab reaches it, Enter or Space fold it out.
            PillButton {
                id: detailsToggle
                objectName: "detailsToggle"
                anchors.verticalCenter: parent.verticalCenter
                iconName: card.details ? "expand_less" : "expand_more"
                text: card.details ? "Hide details" : "Details"
                onClicked: card.details = !card.details
            }

            DialogButtons {
                PillButton {
                    text: "Cancel"
                    onClicked: card.request?.close("Cancel")
                }
                PillButton {
                    text: "Authenticate"
                    on: true
                    // Also before the system asks: the answer waits for it (PolkitState.submit).
                    enabled: !(card.request?.checking ?? false)
                    onClicked: card.accept()
                }
            }
        }
    }
}
