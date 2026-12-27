import QtQuick
import Quickshell.Hyprland
import "../kit/qs"
import "../kit/qs/hypr.js" as Hypr

// The monitors where a window on the shown workspace reaches into the bar's strip, for Settings →
// Bar → Hide the bar → Smart (the rule, judged without the bar's own reservation, is
// kit/qs/hypr.js coveredMonitors). Read again right after each event that can change it (a window
// opened, closed, moved, made floating or fullscreen, a workspace switched), and every 750 ms while
// a floating window shows, which Hyprland moves and sizes without an event. Asks nothing while
// `active` is off.
QtObject {
    id: root

    property bool active: false
    // The strip's height, the gap above it included.
    property int strip: 0
    property var names: []
    property bool polls: false

    function on(name) {
        return names.includes(name);
    }

    readonly property HyprQuery query: HyprQuery {
        what: ["monitors", "clients"]
        onDone: r => {
            if (!r || !root.active)
                return;
            const now = Hypr.coveredMonitors(r.monitors, r.clients, root.strip);
            if (now.join() !== root.names.join())
                root.names = now;
            root.polls = Hypr.floatingOn(r.clients, r.monitors.reduce((ws, m) => ws.concat(Hypr.shownWorkspaces(m)), []));
        }
    }

    readonly property var changes: ["openwindow", "closewindow", "movewindow", "changefloatingmode", "fullscreen", "workspace", "focusedmon", "activespecial", "moveworkspace", "monitoradded", "monitorremoved", "configreloaded"]
    readonly property Connections hyprEvents: Connections {
        target: root.active ? Hyprland : null
        function onRawEvent(event) {
            if (root.changes.some(n => event.name.startsWith(n)) && !root.soon.running)
                root.soon.start();
        }
    }
    // One read for a burst of events (a switch sends workspace and focusedmon together).
    readonly property Timer soon: Timer {
        interval: 16
        onTriggered: root.query.run()
    }
    readonly property Timer poll: Timer {
        interval: 750
        repeat: true
        running: root.active && root.polls
        onTriggered: root.query.run()
    }

    onActiveChanged: {
        if (active) {
            query.run();
            return;
        }
        names = [];
        polls = false;
    }
    onStripChanged: if (active)
        query.run()
    Component.onCompleted: if (active)
        query.run()
}
