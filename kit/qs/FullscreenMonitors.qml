pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Hyprland
import "hypr.js" as Hypr

// The monitors that show a fullscreen window right now, read again on every event that can
// change it. Hyprland hides a monitor's Top layers at the moment a window there goes fullscreen,
// not a layer that maps later: a bar started or reloaded during a game stood over it. A Top layer
// that should stay out of a fullscreen app unmaps while `on(name)` (the dock has its own rule).
Singleton {
    id: root

    property var names: []

    function on(name) {
        return names.includes(name);
    }

    HyprQuery {
        id: query
        what: ["monitors", "clients"]
        onDone: r => {
            if (!r)
                return;
            const now = Hypr.fullscreenMonitors(r.monitors, r.clients);
            if (now.join() !== root.names.join())
                root.names = now;
        }
    }

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (/fullscreen|workspace|focusedmon|monitor|window|special/.test(event.name) && !soon.running)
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
