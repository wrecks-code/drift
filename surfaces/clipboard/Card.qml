import QtQuick
import "kit/qs"
import "kit"
import "kit/motion"
import "kit/motion/motion.js" as M
import "clip.js" as C
import "kit/qs/listkeys.js" as ListKeys

// The picker's panel without its window (tests load it as it is): the search with the filters,
// the list, the preview of the selected entry and the keys at the foot. `picker` is Clipboard.qml.
Item {
    id: card

    required property var picker
    readonly property var history: picker.history
    // Qt reports a move when the list scrolls under a still pointer, and the panel opens under a
    // resting one: only a real move picks a row.
    readonly property PointerMoves moves: PointerMoves {}
    Connections {
        target: card.picker
        function onOpening() {
            card.moves.reset();
        }
    }
    // The window is the one on screen: the search takes the keyboard when it opens.
    property bool focusOnShow: true
    readonly property alias input: field.input
    readonly property alias list: list
    readonly property alias preview: preview
    readonly property alias countText: count.text
    readonly property real listSpan: Math.round((card.width - 2 * Sizes.panelPad + Sizes.spaceL) * 0.48)
    // The height the panel needs: the search, the filters, as many rows as there are
    // entries (at least four, at most `Config.rows`) and the foot. Counted from all the
    // entries, not the ones a search leaves, so the panel keeps its height while typing.
    readonly property int listRows: Math.max(4, Math.min(Config.rows, history.entries.length))
    // The filter chips: always at Normal and Large; at Small only while the pointer is over the
    // search (or the chips themselves) and for a moment after Ctrl+Tab switched the filter.
    // Hidden, they take no room: the list starts under the search.
    property bool tabbed: false
    readonly property bool chipsShown: !Config.chipsOnHover || topHover.hovered || tabbed
    readonly property real listTop: field.y + field.height + Sizes.spaceM + (Config.chipsOnHover ? 0 : chips.height + Sizes.spaceM)
    readonly property real naturalHeight: listTop + listRows * (Config.rowHeight + list.spacing) - list.spacing + Sizes.spaceS + foot.height + Sizes.spaceM

    // Escape closes the panel whatever holds the focus in its window, not only the search.
    Shortcut {
        sequences: ["Escape"]
        context: Qt.WindowShortcut
        enabled: card.picker.shown
        onActivated: card.picker.close("Escape")
    }

    // The panel; clicks inside stay inside.
    PanelCard {
        anchors.fill: parent
    }

    // ---- search and filters ----

    DriftInput {
        id: field
        x: Sizes.panelPad
        y: Sizes.panelPad
        width: card.width - 2 * Sizes.panelPad
        kind: "search"
        iconName: "content_paste_search"
        placeholderText: "Search the clipboard"
        accessibleName: "Search the clipboard history"
        trailing: count.width + Sizes.spaceM
        focus: true
        text: card.picker.query
        onTextEdited: card.picker.query = text

        Connections {
            target: card.picker
            function onQueryChanged() {
                if (field.input.text !== card.picker.query)
                    field.input.text = card.picker.query;
            }
            function onShownChanged() {
                card.tabbed = false;
                if (card.picker.shown && card.focusOnShow)
                    field.input.forceActiveFocus();
            }
        }

        onKeyPressed: ev => {
            const p = card.picker;
            const shift = (ev.modifiers & Qt.ShiftModifier) !== 0;
            switch (ev.key) {
            case Qt.Key_Return:
            case Qt.Key_Enter:
                p.pick(p.current, shift);
                break;
            case Qt.Key_P:
                // Ctrl+P pins the entry or unpins it; a plain P is typed.
                if (!(ev.modifiers & Qt.ControlModifier))
                    return;
                p.togglePin(p.current);
                break;
            case Qt.Key_Delete:
                // In the middle of the query Delete edits it; at its end it removes the entry.
                if (field.input.cursorPosition < field.input.text.length)
                    return;
                p.removeCurrent();
                break;
            default:
                {
                    // STANDARDS → Behaviour's key table: kit/qs/listkeys.js. Tab and the
                    // arrows the entries, Ctrl+Tab the filter.
                    const to = ListKeys.target({ key: ev.key, modifiers: ev.modifiers, selected: p.selected, count: p.shownEntries.length });
                    if (!to) {
                        // No entry to move to: Tab stays in the field instead of Qt moving the
                        // focus on to the chips, where typing and Escape no longer reach it.
                        if (ev.key !== Qt.Key_Tab && ev.key !== Qt.Key_Backtab)
                            return;
                        break;
                    }
                    if (to.kind === "section") {
                        p.cycleKind(to.by);
                        card.showChipsAwhile();
                    } else {
                        p.selected = to.select;
                    }
                }
            }
            ev.accepted = true;
        }

        Text {
            textFormat: Text.PlainText
            id: count
            x: parent.width - width - field.endInset
            anchors.verticalCenter: parent.verticalCenter
            // With the chips hidden the filter in use is named here.
            text: (card.picker.kind !== "all" && !card.chipsShown ? C.KIND_LABELS[card.picker.kind] + " · " : "") + card.picker.shownEntries.length + (card.picker.shownEntries.length === 1 ? " entry" : " entries")
            color: Colours.textSecondary
            font.family: DriftSettings.font
            font.pixelSize: Sizes.textS
        }
    }

    function showChipsAwhile() {
        tabbed = true;
        chipsLinger.restart();
    }
    Timer {
        id: chipsLinger
        interval: 2500
        onTriggered: card.tabbed = false
    }

    // Where the pointer shows the chips at Small: the search, and the chips while they show.
    Item {
        width: card.width
        height: card.chipsShown ? chips.y + chips.height + Sizes.spaceSM : field.y + field.height + Sizes.spaceSM
        HoverHandler {
            id: topHover
            enabled: Config.chipsOnHover
        }
    }

    Appear {
        id: chipsIn
        shown: card.chipsShown
        cfg: Config.motion
    }

    // The filter in use is filled and bold.
    Row {
        id: chips
        x: Sizes.panelPad
        y: field.y + field.height + Sizes.spaceM
        spacing: Sizes.spaceSM
        opacity: chipsIn.o
        visible: chipsIn.present

        Repeater {
            model: C.KINDS

            delegate: PillButton {
                required property string modelData
                text: C.KIND_LABELS[modelData]
                on: card.picker.kind === modelData
                onClicked: card.picker.kind = modelData
            }
        }
    }

    // ---- list and preview ----

    // One row per entry (kit/qs KeyedModel): a deleted entry's row plays out and gives its
    // room back, so the rows under it close the gap; rows the filter drops go at once.
    KeyedModel {
        id: rows
        source: card.picker.shownEntries
        key: e => C.rowKey(e)
    }

    ListView {
        id: list
        // The rows' fill stands a little out of the search field's edge; their content lines up.
        x: Sizes.panelPad - Sizes.spaceSM
        y: card.chipsShown ? chips.y + chips.height + Sizes.spaceM : card.listTop
        Behavior on y {
            NumberAnimation {
                duration: M.moveMs(Config.motion)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: M.sizeCurve(Config.motion)
            }
        }
        // Its scrollbar takes a strip of the list's share, never a row's room or the preview's.
        width: card.listSpan - (listBar.visible ? listBar.width + Sizes.spaceXS : 0)
        height: foot.y - y - Sizes.spaceS
        clip: true
        spacing: Sizes.spaceXXS
        boundsBehavior: Flickable.StopAtBounds
        model: rows
        // The selection is an index in the shown entries; a leaving row sits among them in the model.
        currentIndex: card.picker.current ? rows.indexOfKey(C.rowKey(card.picker.current)) : -1
        highlightFollowsCurrentItem: false
        onCurrentIndexChanged: {
            const it = currentIndex >= 0 ? itemAtIndex(currentIndex) : null;
            if (it)
                listBar.reveal(it.y - originY, it.height);
        }
        cacheBuffer: 640

        delegate: Item {
            id: slot
            required property string key
            required property bool leaving
            // Frozen once it leaves: a row that left keeps its entry until it is gone.
            property var entry: rows.values[key]
            readonly property int at: card.picker.shownEntries.findIndex(e => C.rowKey(e) === key)
            width: list.width
            height: entryRow.height * gone.room
            clip: gone.running

            // Deleted (ClipboardState.removing): plays out in the motion style; anything else leaves at once.
            onLeavingChanged: {
                if (!leaving)
                    return;
                entry = entry;
                if (key !== card.picker.removing || !gone.present)
                    rows.done(key);
            }
            Appear {
                id: gone
                shown: !slot.leaving
                cfg: Config.motion
                onPresentChanged: if (!present && slot.leaving)
                    rows.done(slot.key)
            }

            EntryRow {
                id: entryRow
                width: parent.width
                opacity: gone.o
                scale: gone.s
                enabled: !slot.leaving
                entry: slot.entry
                selected: !slot.leaving && slot.at === card.picker.selected
                history: card.history
                onPointerAt: p => {
                    if (card.moves.moved(p))
                        card.picker.selected = slot.at;
                }
                onPicked: {
                    card.picker.selected = slot.at;
                    card.picker.pick(slot.entry, false);
                }
                onPinTapped: card.picker.togglePin(slot.entry)
            }
        }
    }

    // Nothing to list: none copied yet, none that matches, or the recording is off (a button
    // switches it on).
    // While there is nothing to preview the state spans the panel, not the list column.
    EmptyState {
        x: (card.width - width) / 2
        y: list.y + (list.height - height) / 2
        visible: card.picker.shownEntries.length === 0 && card.history.loaded
        width: card.width - 2 * Sizes.panelPad
        iconName: !card.history.recording ? "content_paste_off" : card.history.entries.length === 0 ? "content_paste" : "search_off"
        text: !card.history.recording ? "Clipboard history is off" : card.history.entries.length === 0 ? "No copied items yet" : "No matches"
        actionText: card.history.recording ? "" : "Turn on"
        onClicked: card.history.turnOn()
    }

    DriftScrollBar {
        id: listBar
        flickable: list
        slim: true
        x: list.x + card.listSpan - width
        y: list.y
        height: list.height
    }

    // As tall as its entry needs, never taller than the list.
    Preview {
        id: preview
        x: list.x + card.listSpan + Sizes.spaceM
        y: list.y
        width: card.width - x - Sizes.panelPad
        maxHeight: list.height
        height: Math.min(maxHeight, naturalHeight)
        entry: card.picker.current
        history: card.history
        visible: !!card.picker.current
    }

    // Under the search, right of the filters. Two steps: the first click asks, the second clears;
    // the question goes away after 4 s.
    PillButton {
        id: clear
        property bool asking: false
        x: card.width - Sizes.panelPad - width
        y: chips.y
        opacity: chipsIn.o
        visible: card.history.recent.length > 0 && chipsIn.present
        text: asking ? "Click again to clear all" : ""
        iconName: "delete_sweep"
        Accessible.name: "Clear history"
        on: asking
        onClicked: {
            if (asking) {
                asking = false;
                card.history.wipe();
            } else {
                asking = true;
                forget.restart();
            }
        }
        Tip {
            shown: clearHover.hovered && !clear.asking
            text: "Clear history"
            above: false
            x: clear.width - width
            y: clear.height + Sizes.spaceSM
        }
        HoverHandler {
            id: clearHover
        }
        Timer {
            id: forget
            interval: 4000
            onTriggered: clear.asking = false
        }
        Connections {
            target: card.picker
            function onShownChanged() {
                clear.asking = false;
            }
        }
    }

    // ---- foot: the key hints (setting) ----

    Item {
        id: foot
        x: Sizes.panelPad
        y: card.height - height - Sizes.spaceM
        width: card.width - 2 * Sizes.panelPad
        // Nothing to say: no room taken.
        height: hints.visible ? Sizes.controlS : 0

        Text {
            id: hints
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width
            visible: Config.conf.keyHints || !card.history.recording
            elide: Text.ElideRight
            // Keys bold, what they do plain.
            text: (Config.conf.keyHints ? [["Enter", Config.conf.enterPastes ? "paste" : "copy"], ["Shift+Enter", Config.conf.enterPastes ? "copy" : "paste"], ["Ctrl+P", "pin"], ["Delete", "remove"], ["Ctrl+Tab", "filter"], ["Esc", "close"]].map(k => "<b>" + k[0] + "</b>&nbsp;" + k[1]).join("&nbsp;&nbsp;&nbsp;&nbsp;") : "") + (card.history.recording ? "" : (Config.conf.keyHints ? "&nbsp;&nbsp;·&nbsp;&nbsp;" : "") + "not recording (cliphist is off)")
            textFormat: Text.StyledText
            color: Colours.textSecondary
            font.family: DriftSettings.font
            font.pixelSize: Sizes.textS
        }
    }
}
