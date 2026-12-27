pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "hypr.js" as Hypr

// Hyprland's request socket for every HyprQuery in this process: no `sh`, no `hyprctl`.
// Queries asked in the same turn of the event loop (four docks after one workspace event, the
// bar's burst) share one connection: one batch with every request once, each query gets its
// part. A query asked later gets a request of its own, so no answer is older than its ask.
// A missing socket (Hyprland restarting), an answer that is not JSON or none within `timeoutMs`
// answers null; a reply in pieces is put together. One connection per request: Hyprland
// answers and closes it.
Singleton {
    id: ipc

    // DRIFT_HYPR_SOCKET: the headless suites' stand-in (bin/drift_lib/hyprstub.py).
    property string path: Quickshell.env("DRIFT_HYPR_SOCKET") || Hypr.socketPath(Paths.runtime, Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE"))
    property int timeoutMs: 1000
    // Requests written so far (the tests count them).
    property int sent: 0
    property var waiting: []

    // Called by HyprQuery.run(); the query's answer(r) gets the result.
    function ask(query) {
        waiting.push(query);
        turn.start();
    }

    Timer {
        id: turn
        interval: 0
        onTriggered: ipc.send()
    }

    function send() {
        const queries = waiting;
        waiting = [];
        if (!queries.length)
            return;
        const what = Hypr.union(queries.map(q => q.what));
        sent++;
        const s = conn.createObject(ipc, {
            path: ipc.path,
            what: what,
            queries: queries
        });
        s.start();
    }

    Component {
        id: conn
        Socket {
            id: s

            property var what: []
            property var queries: []
            property string buf: ""
            property bool over: false
            readonly property Timer timeout: Timer {
                interval: ipc.timeoutMs
                onTriggered: s.finish(null, true)
            }

            function start() {
                timeout.start();
                connected = true;
            }

            // `close`: only from a whole answer in the read handler. From Qt's error or
            // disconnect signal the socket is still inside its own emission: closing or deleting
            // it there crashed qs ("unknown request"), so it goes a moment later.
            function finish(r, close) {
                if (over)
                    return;
                over = true;
                timeout.stop();
                // Closing as soon as the answer is whole, before Hyprland does, keeps Qt from
                // logging a "PeerClosedError" for every request.
                if (close && connected)
                    connected = false;
                // A query whose owner went away meanwhile (a widget taken off the bar) is skipped.
                for (const q of queries) {
                    if (q && typeof q.answer === "function")
                        q.answer(r ? Hypr.pick(r, q.what) : null);
                }
                s.destroy(100);
            }

            onConnectedChanged: {
                if (connected) {
                    write(Hypr.request(what));
                    s.flush();
                } else {
                    finish(Hypr.parse(what, buf));
                }
            }
            onError: finish(Hypr.parse(what, buf))
            parser: SplitParser {
                splitMarker: ""
                onRead: data => {
                    s.buf += data;
                    const r = Hypr.parse(s.what, s.buf);
                    if (r)
                        s.finish(r, true);
                }
            }
        }
    }
}
