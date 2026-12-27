import QtQuick
import Quickshell
import Quickshell.Hyprland
import "../../kit/qs"
import "layout.js" as L

// drift · Keyboard Layout's data: the active layout ("de", "us") from Hyprland's keyboard list
// (HyprQuery), read again on Hyprland's `activelayout` event; a test sets `state` and `run`.
QtObject {
    id: root

    property var state: null
    readonly property string code: L.label(state)

    // The switch key's own action; Hyprland answers with `activelayout`, which refreshes the pill.
    property var run: cmd => Quickshell.execDetached(cmd)
    function next() {
        run(["hyprctl", "switchxkblayout", "all", "next"]);
    }

    readonly property HyprQuery query: HyprQuery {
        what: ["devices"]
        running: true
        onDone: r => root.state = L.read(r?.devices)
    }

    readonly property Connections events: Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name === "activelayout" || event.name === "configreloaded")
                root.query.run();
        }
    }
}
