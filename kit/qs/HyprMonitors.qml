import QtQuick
import Quickshell
import Quickshell.Hyprland
import "hypr.js" as Hypr

// The monitors Hyprland reports and the focused one.
// - Default: asked again every 3 s while `running` (a settings page that lists the connected
//   monitors: bind `running` to its visibility where it can hide).
// - `events: true` (a surface): asked at the start and 100 ms after a focusedmon, a monitor added
//   or removed, a config reload or a change of Quickshell's screens; no polling.
// `monitors` is Hyprland's list ([] until read; `known` is null until then), `focused` the focused
// monitor's connector name (hypr.js `focused`). A failed read keeps the last list.
Timer {
    id: root

    property var monitors: []
    property bool read: false
    readonly property var known: read ? monitors : null
    readonly property string focused: Hypr.focused(Hyprland.focusedMonitor?.name, monitors)
    property bool events: false

    function refresh() {
        query.run();
    }

    interval: events ? 100 : 3000
    repeat: !events
    triggeredOnStart: !events
    running: !events
    onTriggered: query.run()
    Component.onCompleted: if (events)
        query.run()

    readonly property HyprQuery query: HyprQuery {
        what: ["monitors"]
        onDone: r => {
            if (r)
                root.monitors = r["monitors"];
            root.read = true;
        }
    }

    // api: HyprMonitors itself (holds the connections while events is on)
    readonly property Connections hyprEvents: Connections {
        target: root.events ? Hyprland : null
        function onRawEvent(event) {
            if (["focusedmon", "monitoradded", "monitorremoved", "configreloaded"].some(n => event.name.startsWith(n)))
                root.restart();
        }
    }
    // api: HyprMonitors itself
    readonly property Connections screens: Connections {
        target: root.events ? Quickshell : null
        function onScreensChanged() {
            root.restart();
        }
    }
}
