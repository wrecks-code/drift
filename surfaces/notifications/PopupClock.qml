import QtQuick
import "parts/notifications"
import "popups.js" as P

// One drawn copy of a popup (NotifStack, NotifDeck) and its time. Notifs counts the copies drawn
// (`present`; the popup is gone once none is left) and the ones that hold its time (`held`).
// `share` is the part of its time left for the water or the bar (-1: none, it stays until closed):
// it runs down with the entry's one clock and stops with it; with "Reduce motion" it drops once a
// second instead of sliding. Nothing runs with "off".
Item {
    id: clock

    property NotifEntry entry: null
    property string key: ""
    property bool present: false
    property bool held: false
    // Let go again it has at least this long (ms).
    property int atLeast: 0
    property string look: "water"
    property bool reduceMotion: false
    property real share: -1
    readonly property bool running: drain.running

    property bool counted: false
    property bool holding: false
    onPresentChanged: tell()
    onHeldChanged: tell()
    Component.onCompleted: tell()
    Component.onDestruction: {
        if (counted)
            Notifs.presence(key, false);
        if (holding && entry)
            entry.holds = Math.max(0, entry.holds - 1);
    }
    function tell() {
        if (holding !== held && entry) {
            holding = held;
            if (!held && entry.timeoutMs > 0)
                entry.leftMs = Math.max(entry.leftMs, Math.min(atLeast, entry.timeoutMs));
            entry.holds = Math.max(0, entry.holds + (held ? 1 : -1));
        }
        if (counted !== present) {
            counted = present;
            Notifs.presence(key, present);
        }
    }

    onReduceMotionChanged: sync()
    onLookChanged: sync()

    function sync() {
        drain.stop();
        const e = entry;
        if (!e || e.timeoutMs <= 0 || look === "off") {
            share = -1;
            return;
        }
        const ms = e.counting && e.since > 0 ? e.leftMs - (Date.now() - e.since) : e.leftMs;
        share = reduceMotion ? P.stepped(ms, e.timeoutMs) : P.fraction(ms, e.timeoutMs);
        if (e.counting && !reduceMotion && share > 0) {
            drain.from = share;
            drain.duration = Math.max(1, ms);
            drain.start();
        }
    }
    // Not a transition: it lasts exactly as long as the popup's time (none with "Reduce motion", above).
    NumberAnimation {
        id: drain
        target: clock
        property: "share"
        to: 0
    }
    Timer {
        interval: P.STEP_MS
        repeat: true
        running: clock.reduceMotion && clock.look !== "off" && (clock.entry?.counting ?? false)
        onTriggered: clock.sync()
    }
    Connections {
        target: clock.entry
        function onCountingChanged() {
            clock.sync();
        }
        function onSinceChanged() {
            clock.sync();
        }
        function onLeftMsChanged() {
            clock.sync();
        }
        function onTimeoutMsChanged() {
            clock.sync();
        }
    }
}
