import QtQuick
import "kit/qs"
import "kit/motion"
import "kit/qs/listkeys.js" as ListKeys
import "kit/motion/motion.js" as M

// The power menu's card without its window (tests load it as it is): a row per action with its
// letter, water that fills the row while it is held, and a line saying what to do. The picked row
// is filled, bold and its icon filled, so it reads without colour. `menu` is PowerState.qml. While log out waits
// for windows that did not close, it lists them with "Wait" and "Log out anyway" instead. A row that
// logind blocks says who under its label; held to the end it asks "… anyway?".
Item {
    id: card

    required property var menu
    // The window is the one on screen: take the keyboard when it opens.
    property bool focusOnShow: true
    readonly property alias rows: rows
    readonly property alias hint: hint.text
    // What the card shows (actions, the windows still open, the question), held while it leaves:
    // it fades with the content it had (STANDARDS → Motion).
    readonly property Held view: Held {
        value: ({
                listing: card.menu.closing === "list",
                asking: card.menu.asking,
                stillOpen: card.menu.stillOpen
            })
        when: card.menu.shown
    }
    readonly property bool listing: view.kept.listing
    readonly property var stillOpen: view.kept.stillOpen
    readonly property alias leftovers: leftovers
    // The "… anyway?" question: the blocked action held to the end, or null.
    readonly property var askingFor: view.kept.asking !== "" ? menu.action(view.kept.asking) : null
    readonly property alias question: question

    implicitWidth: Sizes.popoutWide
    // Under the content: a gap, the hint at the foot and the panel's edge below it.
    readonly property real footRoom: Sizes.spaceXL + hint.height + Sizes.spaceL
    // The height follows the view on the style's move token: 0 with "Reduce motion".
    readonly property real wantHeight: (listing ? leftovers.y + leftovers.height : askingFor ? question.y + question.height : list.y + list.height) + footRoom
    implicitHeight: wantHeight
    Behavior on implicitHeight {
        NumberAnimation {
            id: grow
            duration: M.moveMs(Config.motion)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: M.sizeCurve(Config.motion)
        }
    }
    readonly property bool resizing: grow.running
    readonly property real held: card.menu.pressing !== "" || card.menu.armed !== "" ? card.menu.progress : 0
    focus: true

    // A menu opening under a resting pointer keeps its default: a hover picks once the pointer moved.
    readonly property PointerMoves moves: PointerMoves {}

    function pointerMoved(id, p) {
        if (moves.moved(p))
            menu.select(id);
    }

    function keyDown(key, modifiers, repeat) {
        if (repeat)
            return true;
        if (key === Qt.Key_Escape) {
            menu.close("Escape");
            return true;
        }
        if (listing) {
            if (modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
                return false;
            if (key === Qt.Key_W)
                menu.waitForWindows();
            else if (key === Qt.Key_X)
                menu.closeAnyway();
            return true;
        }
        if (askingFor) {
            if (modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
                return false;
            if (key === Qt.Key_A)
                menu.runAnyway();
            return true;
        }
        // With Super, Ctrl or Alt down it is a shortcut meant for something else (Super+X again).
        if (modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
            return false;
        if (key === Qt.Key_Return || key === Qt.Key_Enter) {
            if (menu.current)
                menu.press(menu.current.id, key);
            return true;
        }
        // STANDARDS → Behaviour's key table: kit/qs/listkeys.js. The actions stand side by
        // side (Left/Right step too), and a short menu's page is the whole of it.
        const n = menu.actions.length;
        // An empty menu still takes the keys (count at least 1).
        const to = ListKeys.target({ key: key, modifiers: modifiers, selected: menu.actions.indexOf(menu.current), count: Math.max(1, n), page: n, row: true });
        if (to) {
            if (n > 0 && to.kind === "step")
                menu.move(to.by);
            else if (n > 0)
                menu.select(menu.actions[to.select].id);
            return true;
        }
        const a = menu.actions.find(x => x.key.charCodeAt(0) === key);
        if (!a)
            return false;
        menu.press(a.id, key);
        return true;
    }

    Keys.onPressed: ev => ev.accepted = card.keyDown(ev.key, ev.modifiers, ev.isAutoRepeat)
    Keys.onReleased: ev => {
        if (!ev.isAutoRepeat)
            card.menu.release(ev.key);
    }
    // Without the keyboard the release would never arrive.
    onActiveFocusChanged: if (!activeFocus)
        menu.cancel()

    Connections {
        target: card.menu
        function onShownChanged() {
            if (!card.menu.shown)
                return;
            card.moves.reset();
            if (card.focusOnShow)
                card.forceActiveFocus();
        }
    }

    // The panel; clicks inside stay inside.
    PanelCard {
        anchors.fill: parent
    }

    // The three views come and go on the style's motion, one leaving as the next arrives.
    Appear {
        id: listAp
        shown: !card.listing && !card.askingFor
        cfg: Config.motion
    }
    Appear {
        id: leftoversAp
        shown: card.listing
        cfg: Config.motion
    }
    Appear {
        id: questionAp
        shown: !!card.askingFor
        cfg: Config.motion
    }

    Column {
        id: list
        x: Sizes.panelPad
        y: Sizes.panelPad
        width: card.width - 2 * Sizes.panelPad
        spacing: Sizes.spaceXS
        visible: listAp.present
        opacity: listAp.o

        // model-exempt: the menu's actions, fixed while it is open
        Repeater {
            id: rows
            model: card.menu.actions

            delegate: ListRow {
                id: row
                required property var modelData
                readonly property bool picked: card.menu.current?.id === modelData.id
                readonly property real filled: card.menu.pressing === modelData.id || card.menu.armed === modelData.id ? card.menu.progress : 0
                readonly property var blockers: card.menu.blockedBy(modelData.id)

                width: list.width
                selected: picked
                iconName: modelData.icon
                text: modelData.name
                // Who blocks it, before the click.
                description: blockers.length > 0 ? "Blocked by " + blockers.join(", ") : ""
                descriptionElide: Text.ElideRight
                // Press and hold: the row's own mouse area below.
                interactive: false
                Accessible.name: modelData.name
                Accessible.description: description

                // The hold, left to right. Cut from a full-width shape, so the corners stay round.
                below: Item {
                    width: row.width
                    height: row.height

                    // The hold fills the row with water, its wave rolling on its own.
                    ProgressWater {
                        anchors.fill: parent
                        level: row.filled
                        radius: row.radius
                    }
                }

                // The key that picks the row, as the Keys page draws a key.
                trailing: Keycap {
                    text: row.modelData.key
                }

                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onPositionChanged: ev => card.pointerMoved(row.modelData.id, mapToItem(null, ev.x, ev.y))
                    onPressed: card.menu.press(row.modelData.id, card.menu.mouse)
                    onReleased: card.menu.release(card.menu.mouse)
                    // Dragged off the row, or the press was taken away: not meant.
                    onContainsMouseChanged: if (!containsMouse && pressed)
                        card.menu.cancel()
                    onCanceled: card.menu.cancel()
                }
            }
        }
    }

    // Log out's windows that are still open.
    Column {
        id: leftovers
        x: Sizes.panelPad
        y: Sizes.panelPad
        width: card.width - 2 * Sizes.panelPad
        spacing: Sizes.spaceSM
        visible: leftoversAp.present
        opacity: leftoversAp.o

        PopoutText {
            role: "heading"
            text: "Still open"
        }
        // model-exempt: plain text lines of the apps still open, read once when the panel asks
        Repeater {
            id: names
            model: card.stillOpen.slice(0, 6)
            delegate: Text {
                required property var modelData
                width: leftovers.width
                text: modelData.name
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: Colours.textSecondary
                font.family: DriftSettings.font
                font.pixelSize: Sizes.textS
            }
        }
        Text {
            textFormat: Text.PlainText
            visible: card.stillOpen.length > 6
            text: "and " + (card.stillOpen.length - 6) + " more"
            color: Colours.textSecondary
            font.family: DriftSettings.font
            font.pixelSize: Sizes.textS
        }
        Text {
            textFormat: Text.PlainText
            width: leftovers.width
            topPadding: Sizes.spaceXS
            text: "Wait: answer them, Drift logs out once they are gone (up to a minute)."
            wrapMode: Text.WordWrap
            color: Colours.textSecondary
            font.family: DriftSettings.font
            font.pixelSize: Sizes.textS
        }
        Item {
            width: 1
            height: Sizes.spaceSM
        }
        DialogButtons {
            PillButton {
                text: "Wait"
                on: true
                onClicked: card.menu.waitForWindows()
            }
            PillButton {
                text: "Log out anyway"
                onClicked: card.menu.closeAnyway()
            }
        }
    }

    // A blocked action held to the end: once more, with who blocks it.
    Column {
        id: question
        x: Sizes.panelPad
        y: Sizes.panelPad
        width: card.width - 2 * Sizes.panelPad
        spacing: Sizes.spaceSM
        visible: questionAp.present
        opacity: questionAp.o

        PopoutText {
            role: "heading"
            text: (card.askingFor?.name ?? "") + " anyway?"
        }
        Text {
            textFormat: Text.PlainText
            width: question.width
            text: "Blocked by " + (card.askingFor ? card.menu.blockedBy(card.askingFor.id).join(", ") : "") + "."
            wrapMode: Text.WordWrap
            color: Colours.textSecondary
            font.family: DriftSettings.font
            font.pixelSize: Sizes.textS
        }
        Text {
            textFormat: Text.PlainText
            width: question.width
            topPadding: Sizes.spaceXS
            text: "It runs past the block. The system may ask for your password."
            wrapMode: Text.WordWrap
            color: Colours.textSecondary
            font.family: DriftSettings.font
            font.pixelSize: Sizes.textS
        }
        Item {
            width: 1
            height: Sizes.spaceSM
        }
        DialogButtons {
            PillButton {
                text: "Cancel"
                on: true
                onClicked: card.menu.stopAsking()
            }
            PillButton {
                text: (card.askingFor?.name ?? "") + " anyway"
                onClicked: card.menu.runAnyway()
            }
        }
    }

    Text {
        textFormat: Text.PlainText
        id: hint
        anchors.horizontalCenter: parent.horizontalCenter
        y: card.height - height - Sizes.spaceL
        text: {
            const m = card.menu;
            if (card.listing)
                return "W waits · X logs out anyway · Esc cancels";
            if (card.askingFor)
                return "A: " + card.askingFor.name.toLowerCase() + " anyway · Esc cancels";
            if (m.armed !== "")
                return "Release to " + m.action(m.armed).name.toLowerCase();
            if (m.pressing !== "")
                return "Keep holding…";
            if (m.tooShort)
                return "Too short: hold it down";
            return m.current?.instant ? "Press Enter · Esc closes" : "Hold Enter or the letter · Esc closes";
        }
        color: card.menu.tooShort || card.menu.pressing !== "" || card.menu.armed !== "" ? Colours.text : Colours.textSecondary
        font.family: DriftSettings.font
        font.pixelSize: Sizes.textS
        font.weight: card.menu.tooShort || card.menu.armed !== "" ? Font.Bold : Font.Normal
    }
}
