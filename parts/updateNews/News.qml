import QtQuick
import Quickshell
import Quickshell.Io
import "../../kit/qs"
import "news.js" as N

// drift · Update News's data: ~/.local/state/auto-updates/news.json (written by whatever
// updates the machine, README.md "The news file"), the boot time, and when the news was last opened. That last one is
// ~/.local/state/drift/updateNews/seen.json, shared by every bar (`drift migrate` imported it once).
// The system's pending updates and a pending restart: ~/.local/state/drift/updates/system.json,
// written by drift-sysupdates (Settings → Updates).
Item {
    id: root

    property var conf: ({})
    // Its writer is not Drift: it lies under ~/.local/state, not by XDG.
    property string newsPath: Paths.home + "/.local/state/auto-updates/news.json"
    property string systemPath: Paths.state + "/updates/system.json"

    property var news: null
    property real lastSeen: 0
    property real bootTime: 0
    property var system: null

    readonly property var attention: news && news.attention ? news.attention : []
    readonly property int unread: N.unread(news, lastSeen, conf.trigger === "attention")
    // The popout lists the pending system updates whatever the trigger is.
    readonly property int systemPending: N.systemPending(system, conf.systemUpdates === true)
    // What the pill counts: the news not opened yet and, unless only decisions count, the system's pending updates.
    readonly property int count: N.pillCount(unread, systemPending, conf.trigger === "attention")
    readonly property bool newsReboot: N.rebootPending(news, bootTime, conf.rebootHint === true)
    readonly property bool rebootPending: newsReboot || N.systemRestart(system, bootTime, conf.rebootHint === true)
    readonly property string rebootReason: N.reason(newsReboot ? news.rebootReason : system?.restart?.why)
    // Only in the bar when there is something to say.
    readonly property bool hasNews: count > 0 || rebootPending

    // Everything there is counts as read (in every bar), also news the pill does not count.
    function markSeen() {
        if (N.fresh(news, lastSeen).length > 0)
            setSeen(Date.now());
    }
    function setSeen(t) {
        lastSeen = t;
        seen.write(JSON.stringify({ lastSeen: t }));
    }

    LiveFile {
        path: root.newsPath
        onRead: text => {
            try {
                root.news = JSON.parse(text);
            } catch (e) {
                root.news = null;
            }
        }
        onGone: root.news = null
    }

    LiveFile {
        path: root.systemPath
        onRead: text => {
            try {
                root.system = JSON.parse(text);
            } catch (e) {
                root.system = null;
            }
        }
        onGone: root.system = null
    }

    StateDir {
        id: state
        part: "updateNews"
    }
    LiveFile {
        id: seen
        path: state.file("seen.json")
        onRead: text => {
            try {
                root.lastSeen = Number(JSON.parse(text).lastSeen) || 0;
            } catch (e) {}
        }
    }

    Process {
        running: true
        command: ["sh", "-c", "awk '/^btime/{print $2}' /proc/stat"]
        stdout: SplitParser {
            onRead: data => {
                const v = parseInt(data);
                if (!isNaN(v))
                    root.bootTime = v * 1000;
            }
        }
    }
}
