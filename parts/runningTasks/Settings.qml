import QtQuick
import Quickshell.Io
import "../../kit"
import "../../kit/qs"
import "defaults.js" as D

DriftPage {
    id: page
    store: "driftRunningTasks"
    defaults: D.defaults

    property bool claude: false
    readonly property Process look: Process {
        running: true
        command: ["test", "-d", Paths.home + "/.claude/sessions"]
        onExited: code => page.claude = code === 0
    }

    DriftCard {
        title: "Behaviour"
        DriftToggle { page: page; key: "showRunning"; description: "Off: only once one waits for you or is finished" }
        DriftSegments { page: page; key: "keepMinutes" }
        // Only where Claude Code keeps sessions.
        DriftToggle { page: page; key: "claudeSessions"; visible: page.claude; description: "Reads Claude's own session files and the end of its chats" }
    }
}
