pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "../qs"
import "../qs/agent.js" as Agent
import "sky.js" as S

// The ISS's orbital elements (TLE) from celestrak.org, for its pass times (sky.js): fetched at most
// every 12 h while referenced, one download however many bars, cached in ~/.cache/drift/iss.json
// so a restart has them at once.
RefCounted {
    id: root

    property var tle: null    // { line1, line2 }
    property real fetchedAt: 0
    property real triedAt: 0

    readonly property string cacheDir: Paths.cache
    property string cachePath: cacheDir + "/iss.json"
    property string url: "https://celestrak.org/NORAD/elements/gp.php?CATNR=25544&FORMAT=tle"
    readonly property int maxAgeMs: 12 * 3600000

    // A failed or unanswered download waits 15 min before the next try.
    function refresh() {
        const t = Date.now();
        if (!active || t - fetchedAt < maxAgeMs || t - triedAt < 15 * 60000)
            return;
        triedAt = t;
        const xhr = new XMLHttpRequest();
        xhr.onreadystatechange = () => {
            if (xhr.readyState !== XMLHttpRequest.DONE || xhr.status !== 200)
                return;
            const value = S.parseTle(xhr.responseText);
            if (!value)
                return;
            root.tle = value;
            root.fetchedAt = Date.now();
            cache.setText(JSON.stringify({ fetched: root.fetchedAt, tle: value }));
        };
        Agent.get(xhr, url);
        xhr.send();
    }

    onActiveChanged: if (active) {
        mkdir.running = true;
        cache.reload();
    }

    FileView {
        id: cache
        path: root.cachePath
        printErrors: false
        onLoaded: {
            try {
                const j = JSON.parse(text());
                if (j.tle && j.fetched > root.fetchedAt) {
                    root.tle = j.tle;
                    root.fetchedAt = j.fetched;
                }
            } catch (e) {}
            root.refresh();
        }
        onLoadFailed: root.refresh()
    }
    Process {
        id: mkdir
        command: ["mkdir", "-p", root.cacheDir]
    }
    Timer {
        interval: 600000
        running: root.active
        repeat: true
        onTriggered: root.refresh()
    }
}
