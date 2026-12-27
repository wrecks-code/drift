pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "../kit/qs"
import "../kit/qs/settings.js" as DS
import "../kit/services/notifications.js" as N
import "../parts/notifications"
import "../parts/notifications/defaults.js" as D

// The Drift bar's side of drift · Notifications, which runs as its own process
// (drift-notifications, NotifHub): the list under the bell and do not disturb as that process
// hands them over a local socket, and what the user does here sent back. Until it answers (not
// running, restarting) `connected` is false: the bell shows that it is not running (hollow, no
// middle click), the list says so; it reconnects every second.
Singleton {
    id: root

    readonly property var conf: DS.read(DriftSettings.store("driftNotifications"), D.defaults)
    readonly property string path: N.socketPath(Paths.runtime, Quickshell.env("DRIFT_NOTIFICATIONS_SOCKET"))
    // Set by the socket's own handlers, not bound to `sock`: on a reload the old generation's Socket
    // still reports the hub closing (PeerClosed) after the new bar has loaded, and a binding on it
    // then runs against a scope that is gone and reads undefined, which a bool refuses.
    property bool connected: false

    // The list under the bell, newest first: { key } rows; the entries themselves are in `byKey`.
    readonly property ListModel list: ListModel {}
    // What the list shows: `list` grouped by app (drift · Notifications → Group by app), an
    // app's newest with its count, the others folded away while its group is closed (`openGroups`).
    readonly property ListModel shown: ListModel {}
    readonly property bool grouping: conf.groupApps
    property var openGroups: ({})
    onGroupingChanged: regroup()
    function toggleGroup(app) {
        const o = Object.assign({}, openGroups);
        if (o[app])
            delete o[app];
        else
            o[app] = true;
        openGroups = o;
        regroup();
    }
    function regroup() {
        const rows = N.grouped(entries(list).map(e => ({ key: e.key, appName: e.appName })), openGroups, grouping);
        for (const r of rows) {
            const e = byKey[r.key];
            if (!e)
                continue;
            e.groupMore = r.more;
            e.groupOpen = r.open;
            e.groupMember = r.member;
            e.groupFolded = r.folded;
        }
        sync(shown, rows.map(r => r.key));
    }
    property var byKey: ({})
    property int unread: 0
    property bool dnd: false
    property real dndUntil: 0
    property bool dndActive: false
    property string dndStatus: "Off"
    // Held back because the screen is shared (not the real do not disturb).
    property bool sharing: false

    // Ages in the list.
    property real now: Date.now()
    Timer {
        running: true
        repeat: true
        interval: 30000
        onTriggered: root.now = Date.now()
    }

    function entry(key) {
        return byKey[key] ?? null;
    }
    function entries(model) {
        const out = [];
        for (let i = 0; i < model.count; i++) {
            const e = byKey[model.get(i).key];
            if (e)
                out.push(e);
        }
        return out;
    }

    // ---- what the user does here ----

    function send(msg) {
        if (!connected)
            return;
        sock.write(JSON.stringify(msg) + "\n");
        sock.flush();
    }
    function toggleDnd() {
        send({ do: "toggleDnd" });
    }
    function showAnyway() {
        send({ do: "showAnyway" });
    }
    function dndFor(minutes) {
        send({ do: "dndFor", minutes: minutes });
    }
    function dndUntilMorning() {
        send({ do: "dndUntilMorning" });
    }
    function markAllRead() {
        send({ do: "markAllRead" });
    }
    function invoke(key, id) {
        send({ do: "invoke", key: key, id: id });
    }
    function remove(key) {
        send({ do: "remove", key: key });
    }
    // The reply field's text.
    function reply(key, text) {
        send({ do: "reply", key: key, text: text });
    }
    // An open list closes on it (NotifCentre).
    signal clearedAll
    function clearAll() {
        send({ do: "clearAll" });
        clearedAll();
    }
    // The list's heading actions, the same under the bell and on Super+N without one (BarStrip).
    readonly property var listActions: [
        { icon: "clear_all", text: "Clear all", run: () => root.clearAll() }
    ]
    // An open list holds the popups back; the server counts it while this bar is connected.
    property int listsOpen: 0
    function listOpened() {
        listsOpen++;
        send({ do: "lists", open: listsOpen });
    }
    function listClosed() {
        listsOpen = Math.max(0, listsOpen - 1);
        send({ do: "lists", open: listsOpen });
    }

    // ---- what the server hands over ----

    function apply(line) {
        let s = null;
        try {
            s = JSON.parse(line);
        } catch (e) {
            return;
        }
        dnd = !!s.dnd;
        dndUntil = Number(s.dndUntil) || 0;
        dndActive = !!s.dndActive;
        dndStatus = String(s.dndStatus ?? "Off");
        sharing = !!s.sharing;
        const rows = Array.isArray(s.list) ? s.list : [];
        const next = {};
        for (const r of rows) {
            const e = byKey[r.key] ?? entryComp.createObject(root, { key: r.key });
            for (const k of ["time", "appName", "appIcon", "image", "summary", "body", "urgency", "actions", "progress", "read", "live", "canReply", "replyHint"])
                if (r[k] !== undefined)
                    e[k] = r[k];
            next[r.key] = e;
        }
        sync(list, rows.map(r => r.key));
        // A gone entry lives on a little: its row in an open list still shows it while it leaves.
        for (const k in byKey)
            if (!next[k])
                byKey[k].destroy(10000);
        byKey = next;
        regroup();
        unread = Number(s.unread) || 0;
    }
    // Rows that stay are moved, not re-created: the list keeps its cards.
    function sync(model, keys) {
        const have = [];
        for (let i = 0; i < model.count; i++)
            have.push(model.get(i).key);
        for (const op of N.reorder(have, keys)) {
            if (op[0] === "remove")
                model.remove(op[1], 1);
            else if (op[0] === "move")
                model.move(op[1], op[2], 1);
            else
                model.insert(op[1], { key: op[2] });
        }
    }
    // Nothing to show while the server is away: its list comes back with it.
    function reset() {
        list.clear();
        shown.clear();
        for (const k in byKey)
            byKey[k].destroy();
        byKey = {};
        unread = 0;
        dnd = false;
        dndActive = false;
        dndStatus = "Off";
        sharing = false;
    }

    // A Socket that failed or lost its server never tries again: a new one each time.
    property Socket sock: null
    function connect() {
        connected = false;
        sock?.destroy();
        sock = sockComp.createObject(root, { path: path });
        sock.connected = true;
    }
    Component {
        id: sockComp
        Socket {
            id: s
            property bool was: false
            onConnectedChanged: {
                if (root.sock === s)
                    root.connected = connected;
                if (connected) {
                    was = true;
                    if (root.listsOpen > 0) {
                        write(JSON.stringify({ do: "lists", open: root.listsOpen }) + "\n");
                        flush();
                    }
                } else if (was) {
                    root.reset();
                    retry.restart();
                }
            }
            onError: {
                if (root.sock === s)
                    root.connected = false;
                retry.restart();
            }
            parser: SplitParser {
                onRead: line => root.apply(line)
            }
        }
    }
    Timer {
        id: retry
        interval: 1000
        onTriggered: if (!root.connected)
            root.connect()
    }
    Component.onCompleted: connect()

    Component {
        id: entryComp
        NotifEntry {}
    }
}
