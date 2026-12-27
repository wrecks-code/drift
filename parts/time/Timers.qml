pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "../../kit/qs"
import "timers.js" as T

// The Time popout's timer and alarm: one of each for every bar on every monitor, kept while the
// popout is closed. When one is due it rings (the freedesktop alarm sound, every few seconds for a
// minute or until dismissed) and asks the bar on the focused monitor to open the popout
// (`ringScreen`). The alarm is kept on disk, so it survives a bar restart.
Singleton {
    id: root

    // "idle" | "running" | "paused" | "ringing"
    property string timerState: "idle"
    property real durationMs: 5 * 60000
    property real endsAt: 0
    property real leftMs: 0
    property string ringScreen: ""
    // Minutes after midnight; `alarmDue` is when it rings next, 0 while it is off.
    property int alarmAt: 7 * 60 + 30
    property real alarmDue: 0
    property bool alarmRinging: false

    signal rang

    function remaining(now) {
        return T.remaining({
            state: timerState,
            endsAt: endsAt,
            leftMs: leftMs,
            durationMs: durationMs
        }, now);
    }

    function start(ms) {
        if (ms !== undefined)
            durationMs = ms;
        endsAt = Date.now() + (ms === undefined && timerState === "paused" ? leftMs : durationMs);
        timerState = "running";
        quiet();
        arm();
    }
    function pause() {
        if (timerState !== "running")
            return;
        leftMs = Math.max(0, endsAt - Date.now());
        timerState = "paused";
        ender.stop();
    }
    function reset() {
        ender.stop();
        timerState = "idle";
        quiet();
    }
    // The wheel: while it runs the end moves, otherwise the duration.
    function nudge(by) {
        if (timerState === "running") {
            endsAt = Math.max(Date.now() + 1000, endsAt + by);
            arm();
        } else if (timerState === "paused") {
            leftMs = Math.max(1000, leftMs + by);
        } else {
            durationMs = T.nudge(durationMs, by);
        }
    }

    // A typed duration: while it runs the time left, paused what is left, otherwise the duration.
    function setDuration(ms) {
        if (timerState === "running") {
            endsAt = Date.now() + ms;
            arm();
        } else if (timerState === "paused") {
            leftMs = ms;
        } else {
            durationMs = ms;
        }
    }

    // One shot to the end, re-armed whenever the end moves; a long wait is checked every minute
    // (a suspend in between ends it on the first check after waking).
    function arm() {
        ender.interval = Math.max(1, Math.min(60000, endsAt - Date.now()));
        ender.restart();
    }
    Timer {
        id: ender
        onTriggered: {
            if (root.timerState !== "running")
                return;
            if (Date.now() < root.endsAt - 5) {
                root.arm();
                return;
            }
            root.timerState = "ringing";
            root.ringNow();
        }
    }

    function toggleAlarm() {
        alarmDue = alarmDue > 0 ? 0 : T.nextAt(alarmAt, Date.now());
        keepAlarm();
    }
    function turnAlarm(hours, by) {
        alarmAt = T.turn(alarmAt, hours, by);
        if (alarmDue > 0)
            alarmDue = T.nextAt(alarmAt, Date.now());
        keepAlarm();
    }
    // A typed alarm time: set, and on.
    function setAlarm(at) {
        alarmAt = at;
        alarmDue = T.nextAt(alarmAt, Date.now());
        keepAlarm();
    }
    function dismissAlarm() {
        alarmRinging = false;
        quiet();
    }
    function keepAlarm() {
        armAlarm();
        alarmFile.setText(JSON.stringify({
            at: alarmAt,
            due: alarmDue
        }));
    }
    function armAlarm() {
        alarmEnder.stop();
        if (alarmDue <= 0)
            return;
        alarmEnder.interval = Math.max(1, Math.min(60000, alarmDue - Date.now()));
        alarmEnder.start();
    }
    Timer {
        id: alarmEnder
        onTriggered: {
            const now = Date.now();
            if (now < root.alarmDue - 5) {
                root.armAlarm();
                return;
            }
            const missed = T.stale(root.alarmDue, now);
            root.alarmDue = 0;
            root.keepAlarm();
            if (missed)
                return;
            root.alarmRinging = true;
            root.ringNow();
        }
    }

    // The Time part's own folder; the alarm sat in the bar's earlier and moves over once.
    StateDir {
        id: state
        part: "time"
        moveFrom: Paths.state + "/bar"
        moveIn: ["alarm.json"]
    }
    FileView {
        id: alarmFile
        path: state.file("alarm.json")
        printErrors: false
        atomicWrites: true
        onLoaded: root.restoreAlarm(text())
    }
    property bool restored: false
    function restoreAlarm(text) {
        if (restored)
            return;
        restored = true;
        try {
            const s = JSON.parse(text);
            alarmAt = s.at;
            alarmDue = s.due;
        } catch (e) {
            console.warn("bar alarm: unreadable alarm.json: " + e);
        }
        armAlarm();
    }

    function ringNow() {
        ringScreen = "";
        focused.run();
        ring.count = 0;
        ring.restart();
        bell.running = false;
        bell.running = true;
    }

    HyprQuery {
        id: focused
        what: ["monitors"]
        onDone: r => {
            root.ringScreen = (r?.monitors ?? []).find(m => m.focused)?.name ?? "";
            root.rang();
        }
    }

    // The sound stops once neither the timer nor the alarm is still ringing.
    function quiet() {
        if (timerState === "ringing" || alarmRinging)
            return;
        ring.stop();
        bell.running = false;
    }
    // The sound again every 3 s, for a minute at most.
    Timer {
        id: ring
        property int count: 0
        interval: 3000
        repeat: true
        onTriggered: {
            if (++count >= 20) {
                stop();
                return;
            }
            bell.running = false;
            bell.running = true;
        }
    }
    Process {
        id: bell
        command: ["pw-play", "/usr/share/sounds/freedesktop/stereo/alarm-clock-elapsed.oga"]
    }
}
