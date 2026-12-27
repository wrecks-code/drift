import QtQuick
import "kit/qs"
import "clip.js" as C
import "kit/qs/listkeys.js" as ListKeys
import "kit/launch/paste.js" as Paste

// The picker's state without any window (tests load it as it is): the search, the filter, the
// selection, and the picked entry, pasted once the picker has left (SurfaceState: open, close, the
// monitor).
SurfaceState {
    id: root
    clickAppid: "driftclipboard"

    property string query: ""
    property string kind: "all"
    property int selected: 0
    // The window that had the keyboard before (terminals paste with Ctrl+Shift+V).
    property string fromClass: ""

    readonly property alias history: history
    readonly property var shownEntries: C.filter(history.entries, kind, query)
    readonly property var current: shownEntries[selected] ?? null

    // Opened from closed or while leaving: a fresh search on the newest entry.
    onOpening: {
        query = "";
        kind = "all";
        selected = 0;
        waitingPick = null;
        active.run();
        history.refresh();
    }

    onFinished: history.release()

    // Enter: paste (or copy, by the setting); `swap` (Shift) does the other.
    // A pick before the list has loaded waits for it: the selection shown then is the newest
    // entry of the answer, not of the list kept from last time.
    property var waitingPick: null

    function pick(e, swap) {
        if (!history.loaded) {
            waitingPick = {
                swap: swap
            };
            return;
        }
        if (!e)
            return;
        const paste = Config.conf.enterPastes !== swap;
        closeThen(() => history.copy(e, paste, Paste.isTerminal(root.fromClass)));
    }

    // Ctrl+Tab: the next filter (Card.qml, kit/qs/listkeys.js's second axis).
    function cycleKind(by) {
        kind = C.KINDS[ListKeys.wrap(C.KINDS.indexOf(kind), by, C.KINDS.length)];
    }

    // Pins the entry (it moves to the top, the selection with it) or unpins it.
    function togglePin(e) {
        if (!e)
            return;
        const was = e.pinned;
        history.togglePin(e);
        selected = was ? Math.max(0, Math.min(selected, shownEntries.length - 1)) : 0;
    }

    // The row key of the entry Delete just removed: its row plays out in the list.
    property string removing: ""

    function removeCurrent() {
        const e = current;
        if (!e)
            return;
        const at = selected;
        removing = C.rowKey(e);
        history.remove(e);
        selected = Math.max(0, Math.min(at, shownEntries.length - 1));
    }

    onQueryChanged: selected = 0
    onKindChanged: selected = 0

    History {
        id: history
        onListed: {
            const w = root.waitingPick;
            root.waitingPick = null;
            if (w && root.shown)
                root.pick(root.current, w.swap);
        }
    }

    HyprQuery {
        id: active
        what: ["activewindow"]
        onDone: r => root.fromClass = r?.activewindow?.class ?? ""
    }
}
