pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Hyprland
import "../kit/qs"
import "workspaces.js" as W

// Workspaces and monitors from Hyprland's JSON (HyprQuery: its request socket, no process), not
// Quickshell's objects, whose workspace ids can be -1 (kit/qs/hypr.js),
// read again on every workspace or monitor event. Shared by every monitor's bar.
Singleton {
    id: root

    property var workspaces: []
    property var monitors: []
    property string raw: ""

    function forMonitor(name) {
        return W.forMonitor(workspaces, monitors, name);
    }

    function focus(id) {
        Hyprland.dispatch(`hl.dsp.focus({ workspace = "${id}" })`);
    }

    HyprQuery {
        id: query
        what: ["workspaces", "monitors"]
        onDone: r => {
            if (!r || r.raw.workspaces + r.raw.monitors === root.raw)
                return;
            root.raw = r.raw.workspaces + r.raw.monitors;
            root.workspaces = r.workspaces;
            root.monitors = r.monitors;
        }
    }

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (/workspace|focusedmon|monitor/.test(event.name) && !soon.running)
                soon.start();
        }
    }

    // One read for a burst of events (a switch sends workspace and focusedmon together).
    Timer {
        id: soon
        interval: 16
        onTriggered: query.run()
    }

    Component.onCompleted: query.run()
}
