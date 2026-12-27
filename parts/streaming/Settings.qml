import QtQuick
import Quickshell
import "../../kit"
import "../../kit/services"
import "defaults.js" as D
import "../../kit/qs"

// Game Streaming: Sunshine as a part. Off until switched on here: every change runs `drift apply`,
// which writes the file drift-streaming.service starts on (~/.config/drift/streaming-on) and starts
// or stops it. The service follows Sunshine's clients and changes the screen while one is
// connected; Sunshine itself is started and stopped by the Quick Settings tile.
DriftPage {
    id: page
    store: "driftStreaming"
    defaults: D.defaults

    readonly property DriftApply applier: DriftApply { page: page }
    readonly property bool on: page.v("enabled") === true
    readonly property string displays: Paths.tool("drift-displays")

    // What drift-streaming sees ({} while it does not run).
    readonly property var status: StreamingStatus.status

    // The profiles of the monitors there are now (drift-displays profiles), "" being "leave them".
    property var choices: []
    readonly property DriftHelper profiles: DriftHelper {
        command: [page.displays, "profiles"]
        onAnswered: data => page.choices = (data.choices ?? []).map(c => c.name).filter(n => n !== "")
    }
    readonly property var profileOptions: {
        const names = page.choices.slice();
        const now = page.v("profile");
        if (typeof now === "string" && now !== "" && names.indexOf(now) < 0)
            names.push(now);
        return [{ label: "Leave the monitors as they are", value: "" }].concat(names.map(n => ({ label: n, value: n })));
    }

    function statusText() {
        switch (page.status.sunshine) {
        case "missing":
            return "Sunshine is not installed: drift deps names the package";
        case "running":
            return page.status.clients > 0 ? "Sunshine runs, a client is connected" : "Sunshine runs and waits for a client";
        case "starting":
            return "Sunshine is starting";
        case "stopped":
            return "Sunshine is stopped";
        default:
            return "Waiting for drift-streaming";
        }
    }

    DriftCard {
        DriftToggle {
            page: page
            key: "enabled"
            description: page.on ? page.statusText() : "Off: nothing of it runs"
        }
    }

    DriftCard {
        title: "While a client is connected"
        description: "Undone when the client leaves, times out or Sunshine stops"
        visible: page.on

        DriftSelect {
            page: page
            key: "profile"
            description: "A Displays profile that keeps the streamed monitor on"
            options: page.profileOptions
        }
        DriftToggle {
            page: page
            visible: Power.isLaptop
            key: "darkScreen"
            description: "The backlight goes off; the stream goes on"
        }
    }

    DriftCard {
        title: "Related"
        DriftLink { to: "driftQuickSettings"; description: "The tile that starts and stops Sunshine" }
    }
}
