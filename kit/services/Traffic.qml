pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "traffic.js" as T

// Network throughput over the physical interfaces, and which apps move it. Each part runs only
// while referenced: `ServiceRef { service: Traffic }` holds the rates (sampled once a second),
// `modules: ["apps"]` the per-app rates. When to show them (dwell, hold, thresholds) is the
// widget's business.
RefCounted {
    id: root

    // Without `modules` a reference holds the rates only: the apps run nethogs as root.
    moduleRefs: ({ rates: 0, apps: 0 })
    defaultModules: ["rates"]
    readonly property bool ratesOn: moduleRefs.rates > 0
    readonly property bool appsOn: moduleRefs.apps > 0

    property real downMbps: 0   // Mbit/s
    property real upMbps: 0     // Mbit/s
    property real sampledAt: 0
    property var last: null

    signal sampled

    function sample(text) {
        const cur = Object.assign({ t: Date.now() }, T.totals(text));
        const r = T.rates(last, cur);
        if (r) {
            downMbps = r.down;
            upMbps = r.up;
        }
        last = cur;
        sampledAt = cur.t;
        sampled();
    }

    onRatesOnChanged: if (!ratesOn) {
        last = null;
        downMbps = 0;
        upMbps = 0;
    }

    FileView {
        id: netDev
        path: "/proc/net/dev"
        blockLoading: true
        printErrors: false
        onLoaded: root.sample(text())
    }

    Timer {
        interval: 1000
        running: root.ratesOn
        repeat: true
        triggeredOnStart: true
        onTriggered: netDev.reload()
    }

    // Per-app rates from nethogs (root, through NOPASSWD sudo), one block a second. It sees UDP
    // too (QUIC video, voice, games), which the unprivileged socket view misses. About 1% of one
    // core at 37 MB/s; it needs ~2 s after a start, so a widget holds it while it
    // shows a transfer, and a click finds the rates already measured. A Watch: nethogs ends when an
    // interface goes away and comes back by itself; while it is down `apps` is empty, never the
    // last block frozen.
    property var apps: []          // [{ pid, name, up, down }] in KB/s
    property int appBlocks: 0      // the first block after a start is incomplete
    property string appsError: ""
    property var block: []
    property var hogsCommand: ["sudo", "-n", "nethogs", "-t", "-C", "-d", "1"]
    // The watcher itself (tests end it).
    readonly property alias appsWatch: hogs

    Watch {
        id: hogs
        wanted: root.appsOn
        command: root.hogsCommand
        onStarted: root.appsError = ""
        onRunningChanged: {
            root.apps = [];
            root.block = [];
            root.appBlocks = 0;
        }
        stdout: SplitParser {
            onRead: line => {
                const r = T.hogsLine(line);
                if (r === "refresh") {
                    if (root.appBlocks > 0)
                        root.apps = root.block;
                    root.appBlocks++;
                    root.block = [];
                } else if (r) {
                    root.block.push(r);
                }
            }
        }
        stderr: StdioCollector {
            id: hogsErr
        }
        onExited: code => {
            if (code !== 0 && code !== 143 && code !== 15 && code !== 9)
                root.appsError = /password|sudo/i.test(hogsErr.text) ? "nethogs needs passwordless sudo" : "nethogs is not running (" + code + ")";
        }
    }
}
