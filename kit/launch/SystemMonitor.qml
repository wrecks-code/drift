pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "../qs"

// The system monitor the stats popouts open: the one chosen in Settings → Default Apps
// (drift-default-apps system-monitor; Mission Center while none is chosen), in its own scope. In the
// kit: the network and performance widgets use it, and a widget imports no surface.
Singleton {
    id: root

    readonly property string tool: Paths.tool("drift-default-apps")

    function open() {
        if (!lookup.running)
            lookup.running = true;
    }

    // The stats popouts' heading icon (network, performance) for the widget's `bar`: the popout
    // closes and lets go of the keyboard (bar.afterClose), then the monitor is looked up and opens.
    function action(bar) {
        return {
            icon: "monitoring",
            text: "Open system monitor",
            run: () => bar?.afterClose(root.open)
        };
    }

    Process {
        id: lookup
        command: [root.tool, "system-monitor"]
        stdout: StdioCollector {
            onStreamFinished: {
                const id = text.trim();
                if (id)
                    Launch.app(id);
                else
                    console.warn("system monitor: none installed");
            }
        }
    }
}
