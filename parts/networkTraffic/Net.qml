import QtQuick
import "../../kit/services"
import "../../kit/bar/dwell.js" as Dwell
import "net.js" as N

// drift · Network Traffic's data: the rates from the Traffic service, when each direction shows
// (dwell and hold), and the per-app rates while the host wants them (`appsWanted`, the open list).
// Shared by the pill and the app list.
Item {
    id: root

    // DS.read(<stored settings>, defaults.js), done by the host.
    property var conf: ({})
    property bool appsWanted: false

    readonly property bool showBoth: conf.style === "both"
    readonly property bool inBytes: conf.unit === "MB"
    readonly property string unitText: inBytes ? "MB/s" : "Mbit/s"
    // Seconds in a row above the line before it appears, and how long it stays after it calms
    // down (docs/STANDARDS.md → Motion): short bursts (a video buffering) stay out of the bar.
    readonly property int appearAfter: 8
    readonly property int holdMs: 6000

    // Mbit/s, sampled once a second.
    readonly property real downMbps: Traffic.downMbps
    readonly property real upMbps: Traffic.upMbps
    readonly property bool downAbove: downMbps >= conf.downThreshold
    readonly property bool upAbove: N.uploadAbove(upMbps, downMbps, conf.upThreshold)

    // Dwell and hold per direction (kit/bar/dwell.js).
    property var downDwell: null
    property var upDwell: null
    property real now: Date.now()
    readonly property bool downShown: Dwell.shown(downDwell, now, holdMs)
    readonly property bool upShown: Dwell.shown(upDwell, now, holdMs)
    readonly property bool active: downShown || upShown
    // Which directions show; frozen while the pill animates out (Drift motion).
    readonly property bool downVis: downShown || (showBoth && active)
    readonly property bool upVis: upShown || (showBoth && active)
    property bool downKeep: false
    property bool upKeep: false

    function step() {
        now = Traffic.sampledAt;
        // appearAfter seconds in a row above the line before it appears (with 2, a
        // video's buffering bursts keep flashing it). Once shown it stays while above.
        downDwell = Dwell.step(downDwell, downAbove, appearAfter, now, holdMs);
        upDwell = Dwell.step(upDwell, upAbove, appearAfter, now, holdMs);
        if (active) {
            downKeep = downVis;
            upKeep = upVis;
        }
    }

    Connections {
        target: Traffic
        function onSampled() {
            root.step();
        }
    }

    // The app with the most traffic right now, for the icon in the pill (`showTopApp`): the same
    // grouping and icon as the app list. Empty while nothing moves (the list's 0.0 line).
    readonly property bool topWanted: conf.showTopApp === true && active
    readonly property var topApp: {
        if (!topWanted)
            return null;
        const groups = Procs.group(Traffic.apps.filter(p => p.pid > 0), ["down", "up"], g => g.down + g.up, 1, 0.1);
        const g = groups.length ? groups[0] : null;
        if (!g || !g.known || fmt(N.kbToMbit(g.down + g.up)) === "0.0")
            return null;
        return { name: g.name, icon: g.icon };
    }

    function fmt(mbit) {
        return N.fmt(mbit, inBytes);
    }

    ServiceRef {
        service: Traffic
    }
    // Measured while a transfer shows, so a click finds the apps already counted.
    ServiceRef {
        service: Traffic
        modules: ["apps"]
        active: root.active || root.appsWanted
    }
    // Names and icons of the processes behind the traffic.
    ServiceRef {
        service: Procs
        active: root.topWanted
    }
}
