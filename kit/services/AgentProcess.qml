import QtQuick
import Quickshell.Io

// A Drift agent (drift-nm-agent, drift-bt-agent): a program that registers with a system service,
// passes on what it asks for one line of JSON at a time, and takes the answers on stdin. Runs
// while `wanted`; it is a Watch: back after 1 s, 2, 4 … if it stops on its own, given up when it
// can't start or ends within 2 s five times in a row (no python-gobject). The asks wait in `asks` (oldest first,
// each with its `id`) until answer() or cancel(), or until the agent says it took one back
// ({ "cancel": id }). Every other line goes to `message` (`{ "ready": true }` sets `ready`, the
// rest is the service's own).
Watch {
    id: agent

    property bool ready: false
    property var asks: []
    readonly property var ask: asks[0] ?? null
    signal message(var m)
    // When the agent stops: its asks and readiness are gone.
    signal stopped

    function answer(id, fields) {
        write(JSON.stringify(Object.assign({
            id: id
        }, fields)) + "\n");
        drop(id);
    }
    function cancel(id) {
        answer(id, {
            cancel: true
        });
    }
    function drop(id) {
        asks = asks.filter(a => a.id !== id);
    }
    function line(text) {
        let m = null;
        try {
            m = JSON.parse(text);
        } catch (e) {
            return;
        }
        if (!m || typeof m !== "object")
            return;
        if (m.ready !== undefined)
            ready = m.ready === true;
        else if (m.ask)
            asks = asks.concat([m.ask]);
        else if (m.cancel !== undefined)
            drop(m.cancel);
        else
            message(m);
    }

    stdinEnabled: true
    stdout: SplitParser {
        onRead: text => agent.line(text)
    }
    onRunningChanged: if (!running) {
        ready = false;
        asks = [];
        stopped();
    }
}
