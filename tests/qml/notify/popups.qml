import QtQuick
import Quickshell
import Quickshell.Io
import "kit/qs"
import "layout.js" as Layout

// Headless test: the real popups' windows (surfaces/notifications/NotifPopups.qml) on the
// suite's own headless sway, with the real server on a private bus (`drift test` runs it in
// dbus-run-session). The hyprctl stand-in names sway's output as the focused monitor, so a popup
// shows there. A ReferenceError or a binding loop while it loads or shows fails the run
// (headless_result reads the output); the checks hold the room for the shadow. Then the
// real-shaped notifications of tests/fixtures/real/notifications.json (a body with line breaks and
// a link, no summary, long action labels) show, and the cards get the layout checks of
// tests/qml/surfacelayout/layout.js. A counting popup's water rolls on its own clock in the
// shown window.
ShellRoot {
    NotifServer {}
    NotifPopups {
        id: popups
    }

    Item {
        id: t

        property int pass: 0
        property int fail: 0
        property int waited: 0
        readonly property var win: popups.instances.find(w => w.visible) ?? null
        readonly property var card: win ? Array.from(win.contentItem.children).find(c => c.busy !== undefined) ?? null : null

        function check(name, ok, info) {
            if (ok) {
                pass++;
            } else {
                fail++;
                console.log("DRIFT-TEST FAIL " + name + (info !== undefined ? " (" + info + ")" : ""));
            }
        }
        // The fixture's notifications, one Notify call each (actions as id, label pairs).
        FileView {
            id: real
            path: Quickshell.env("DRIFT_FIXTURES") + "/notifications.json"
            blockLoading: true
        }
        property var calls: []
        property int sent: 0
        function sendReal() {
            const d = JSON.parse(real.text());
            for (const kind of ["body", "noSummary", "longActions"])
                for (const n of d[kind]) {
                    const acts = (n.actions ?? []).reduce((a, label, i) => a.concat(["a" + i, label]), []);
                    calls.push(["busctl", "--user", "call", "--", "org.freedesktop.Notifications", "/org/freedesktop/Notifications", "org.freedesktop.Notifications", "Notify", "susssasa{sv}i", n.app, "0", "", n.summary, n.body, String(acts.length)].concat(acts).concat(["0", "0"]));
                }
            sent = calls.length;
            nextCall();
        }
        function nextCall() {
            if (calls.length > 0)
                realSend.exec(calls.shift());
        }
        Process {
            id: realSend
            onExited: t.nextCall()
        }
        readonly property int present: card ? Array.from(card.children).filter(c => c.present).length : 0
        property var problems: ({})
        TextMetrics {
            id: metrics
        }
        function wordWidth(word, font) {
            metrics.font = font;
            metrics.text = word;
            return metrics.advanceWidth;
        }
        function layout() {
            Layout.measure(card, "popups", wordWidth, (kind, what) => {
                const p = Object.assign({}, problems);
                p[kind] = (p[kind] ?? []).concat([what]);
                problems = p;
            });
            for (const kind of Layout.KINDS) {
                const list = problems[kind] ?? [];
                check("real content: no " + kind, list.length === 0, list.length + ": " + list.slice(0, 8).join("; "));
            }
        }
        // Every NotifCard under an item (a popup's delegate holds one).
        function cardsIn(item) {
            const out = [];
            for (const c of Array.from(item.children)) {
                if (c.waveRolls !== undefined)
                    out.push(c);
                else
                    out.push(...cardsIn(c));
            }
            return out;
        }
        function finish() {
            check("one window per screen", popups.instances.length === Quickshell.screens.length && Quickshell.screens.length > 0, popups.instances.length + " for " + Quickshell.screens.length);
            check("a popup maps its monitor's window", win !== null);
            if (win) {
                check("the window leaves room for the shadow (pad = Sizes.spaceXL)", win.pad === Sizes.spaceXL && win.pad > 0, "pad " + win.pad + ", spaceXL " + Sizes.spaceXL);
                check("the cards start pad in from the window's left edge", card !== null && card.x === win.pad, card ? "x " + card.x : "no stack");
                check("the fixture's notifications show", sent > 0 && present >= sent, present + " of " + sent + " (and the first)");
                if (card) {
                    const cards = cardsIn(card).filter(c => c.counts);
                    check("time left as water: its wave rolls on its own clock in the shown window", cards.some(c => c.waveRolls), cards.map(c => c.waveRolls).join());
                    layout();
                }
            }
            console.log("DRIFT-TEST RESULT pass=" + pass + " fail=" + fail);
            Qt.exit(fail > 0 ? 1 : 0);
        }

        Process {
            id: send
            command: ["busctl", "--user", "call", "--", "org.freedesktop.Notifications", "/org/freedesktop/Notifications", "org.freedesktop.Notifications", "Notify", "susssasa{sv}i", "Mail", "0", "", "A popup", "with a body", "0", "0", "-1"]
        }
        // The server owns its name a moment after the start; the first popup sends the fixture's, and
        // those shown end the wait (60 s at most).
        Timer {
            interval: 500
            running: true
            repeat: true
            onTriggered: {
                t.waited += interval;
                if (t.win !== null && t.sent === 0) {
                    t.sendReal();
                } else if (t.sent > 0 && t.calls.length === 0 && !realSend.running && t.present >= t.sent || t.waited > 60000) {
                    stop();
                    t.finish();
                } else if (t.win === null && !send.running && t.waited % 3000 === 500) {
                    send.running = true;
                }
            }
        }
    }
}
