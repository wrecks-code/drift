import QtQuick
import Quickshell.Io

// A long-running watcher (`nmcli monitor`, `nvidia-smi -lms`, `inotifywait -m`): runs while
// `wanted`, and when it ends on its own (NetworkManager restarted, the driver reloaded, killed)
// it comes back after 1 s, then 2, 4 … at most a minute apart; a run that lasted a minute starts
// the wait at 1 s again. A program that is missing, or ends within 2 s five times in a row,
// can't run here: it stays off (`gaveUp`) until `wanted` goes off and on again. `restarts` counts
// the comebacks. Set `wanted`, never `running`. `firstBackoffMs`: the first wait (tests shorten it).
Process {
    id: watch

    property bool wanted: false
    property int restarts: 0
    readonly property bool gaveUp: quickEnds >= 5
    property int quickEnds: 0
    property int firstBackoffMs: 1000
    property int backoffMs: firstBackoffMs
    readonly property int maxBackoffMs: 60000
    property real startedAt: 0
    property bool started: false

    onWantedChanged: {
        quickEnds = 0;
        backoffMs = firstBackoffMs;
        sync();
    }
    Component.onCompleted: sync()
    function sync() {
        if (!wanted) {
            again.stop();
            running = false;
        } else if (!running && !again.running && !gaveUp) {
            running = true;
        }
    }

    onRunningChanged: {
        if (running) {
            started = true;
            startedAt = Date.now();
            return;
        }
        if (!wanted)
            return;
        const lasted = started ? Date.now() - startedAt : 0;
        quickEnds = !started ? 5 : lasted < 2000 ? quickEnds + 1 : 0;
        started = false;
        if (gaveUp)
            return;
        if (lasted >= maxBackoffMs)
            backoffMs = firstBackoffMs;
        again.interval = backoffMs;
        again.restart();
        backoffMs = Math.min(maxBackoffMs, backoffMs * 2);
    }

    property Timer again: Timer {
        onTriggered: if (watch.wanted && !watch.running) {
            watch.restarts++;
            watch.running = true;
        }
    }
}
