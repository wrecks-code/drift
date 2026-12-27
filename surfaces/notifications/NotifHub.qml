import QtQuick
import Quickshell
import Quickshell.Io
import "kit/qs"
import "kit/services/notifications.js" as N

// The Drift bar's way in (NotifLink on its side): a local socket in the runtime dir. Every bar
// that connects gets the list and do not disturb as one JSON line, and again whenever they change;
// it sends what the user did there, one JSON line each ({ "do": "invoke", "key", "id" },
// { "do": "reply", "key", "text" } …). The
// lists open in a bar count only while it is connected, so a bar that dies with its list open
// doesn't hold the popups back.
Scope {
    id: hub

    readonly property string path: N.socketPath(Paths.runtime, Quickshell.env("DRIFT_NOTIFICATIONS_SOCKET"))
    property var clients: []

    SocketServer {
        active: true
        path: hub.path
        handler: Socket {
            id: client

            property int listsOpen: 0

            onConnectedChanged: {
                if (connected) {
                    hub.clients = hub.clients.concat([client]);
                    hub.send(client, hub.snapshot());
                } else {
                    hub.clients = hub.clients.filter(c => c !== client);
                    hub.countLists();
                }
            }
            parser: SplitParser {
                onRead: line => hub.handle(client, line)
            }
        }
    }

    // What the bell and the list draw.
    function snapshot() {
        return JSON.stringify({
            dnd: Notifs.dnd,
            dndUntil: Notifs.dndUntil,
            dndActive: Notifs.dndActive,
            dndStatus: Notifs.dndStatus,
            sharing: Notifs.sharing,
            unread: Notifs.unread,
            list: Notifs.entries(Notifs.list).map(N.shared)
        }) + "\n";
    }
    function send(c, text) {
        if (!c.connected)
            return;
        c.write(text);
        c.flush();
    }
    // Once per event-loop turn, however many things changed.
    property bool pending: false
    function publish() {
        if (pending)
            return;
        pending = true;
        Qt.callLater(() => {
            pending = false;
            const text = snapshot();
            for (const c of clients)
                send(c, text);
        });
    }
    Connections {
        target: Notifs
        function onChanged() {
            hub.publish();
        }
    }

    function countLists() {
        Notifs.setListsOpen(clients.reduce((n, c) => n + c.listsOpen, 0));
    }

    function handle(c, line) {
        let m = null;
        try {
            m = JSON.parse(line);
        } catch (e) {
            return;
        }
        switch (m?.do) {
        case "lists":
            c.listsOpen = Math.max(0, Number(m.open) || 0);
            countLists();
            break;
        case "invoke":
            Notifs.invoke(String(m.key), String(m.id));
            break;
        case "reply":
            Notifs.reply(String(m.key), String(m.text ?? ""));
            break;
        case "remove":
            Notifs.remove(String(m.key));
            break;
        case "clearAll":
            Notifs.clearAll();
            break;
        case "markAllRead":
            Notifs.markAllRead();
            break;
        case "toggleDnd":
            Notifs.toggleDnd();
            break;
        case "showAnyway":
            Notifs.showAnyway();
            break;
        case "dndFor":
            Notifs.dndFor(Number(m.minutes) || 60);
            break;
        case "dndUntilMorning":
            Notifs.dndUntilMorning();
            break;
        }
    }
}
