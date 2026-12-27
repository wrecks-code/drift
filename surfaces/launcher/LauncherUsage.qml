import QtQuick
import Quickshell
import Quickshell.Io
import "kit/qs"

// What the launcher remembers between opens: its own launch counts and times and the Recent list
// (in ~/.local/state/drift/launcher, written only here), plus the seed counts `drift migrate` imported (read only).
Scope {
    id: st

    readonly property string home: Paths.home
    // While the launcher is up, a launch's new counts wait and are applied once it is gone:
    // applied at once they re-sorted the most-used row while it faded, so it looked like another
    // app was clicked.
    property bool holding: false

    // The imported launcher counts (seed.json, written once by `drift migrate`; read only) plus launches made from here.
    property var seedUsage: ({})
    property var ownUsage: ({})
    property var launches: ({})
    property var recent: []
    property var pendingLaunches: null
    property var pendingUsage: null

    function usageOf(id) {
        return (seedUsage[id]?.usageCount ?? 0) + (ownUsage[id] ?? 0);
    }

    function addLaunch(id) {
        const o = Object.assign({}, pendingUsage ?? ownUsage);
        o[id] = (o[id] ?? 0) + 1;
        pendingUsage = o;
        usageFile.setText(JSON.stringify(o, null, 2) + "\n");
        const now = Date.now();
        const l = {};
        const old = pendingLaunches ?? launches;
        for (const k in old) {
            const ts = old[k].filter(t => now - t < 120 * 86400000);
            if (ts.length)
                l[k] = ts;
        }
        l[id] = (l[id] ?? []).concat([now]).slice(-40);
        pendingLaunches = l;
        if (!holding)
            applyPending();
        launchesFile.setText(JSON.stringify(l) + "\n");
    }

    function applyPending() {
        if (pendingUsage)
            ownUsage = pendingUsage;
        if (pendingLaunches)
            launches = pendingLaunches;
        pendingUsage = null;
        pendingLaunches = null;
    }

    function remember(r) {
        const key = JSON.stringify(r);
        const list = [r].concat(recent.filter(x => JSON.stringify(x) !== key)).slice(0, 30);
        recent = list;
        recentFile.setText(JSON.stringify(list, null, 2) + "\n");
    }

    StateDir {
        id: stateDir
        part: "launcher"
    }

    LiveFile {
        path: stateDir.file("seed.json")
        onRead: text => {
            try {
                st.seedUsage = JSON.parse(text);
            } catch (e) {
                console.warn("launcher: cannot parse seed.json", e);
            }
        }
    }

    FileView {
        id: usageFile
        path: stateDir.file("usage.json")
        printErrors: false
        onLoaded: {
            try {
                st.ownUsage = JSON.parse(text());
            } catch (e) {
                console.warn("launcher: cannot parse usage.json", e);
            }
        }
    }

    FileView {
        id: recentFile
        path: stateDir.file("recent.json")
        printErrors: false
        onLoaded: {
            try {
                st.recent = JSON.parse(text());
            } catch (e) {
                console.warn("launcher: cannot parse recent.json", e);
            }
        }
    }

    FileView {
        id: launchesFile
        path: stateDir.file("launches.json")
        printErrors: false
        onLoaded: {
            try {
                st.launches = JSON.parse(text());
            } catch (e) {
                console.warn("launcher: cannot parse launches.json", e);
            }
        }
    }
}
