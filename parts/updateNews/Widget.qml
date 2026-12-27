import QtQuick
import Quickshell
import Quickshell.Io
import "../../kit/qs"

// drift · Update News in the Drift bar: a restart that is due, what needs the user, the pending
// updates and the news since it was last open; closing it marks them as seen, so the list holds still
// while it is read. Its actions count again (drift-sysupdates
// through its unit) and run the distribution's update in the default terminal.
NewsPill {
    id: root

    property var bar: null
    readonly property string sysupdates: Paths.tool("drift-sysupdates")

    property bool popoutOpen: false
    onPopoutOpenChanged: if (!popoutOpen)
        newsData.markSeen()

    readonly property News newsData: News {
        conf: root.conf
    }
    news: newsData

    readonly property real popoutWidth: Sizes.popoutNormal
    readonly property var popoutActions: [
        { icon: "refresh", text: "Refresh", run: () => recount.running = true }
    ]
    readonly property Process recount: Process {
        command: ["sh", "-c", "systemctl --user start drift-sysupdates.service || exec \"$0\"", root.sysupdates]
    }
    readonly property Component popout: Component {
        Popout {
            conf: root.conf
            look: root.look
            news: root.newsData
            // The action at the bottom (WIDGETS: the heading holds refresh).
            onUpdateRequested: root.bar?.launch(["xdg-terminal-exec", root.sysupdates, "--upgrade"], "Update")
        }
    }
}
