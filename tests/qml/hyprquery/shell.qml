import QtQuick
import Quickshell
import "kit/qs"

// HyprQuery over Hyprland's request socket, against fake_hypr.py (tests/unit/test_hyprquery.py):
// one request for a burst, replies in pieces, a reply that never ends, two at once, no socket.
ShellRoot {
    id: t

    property int pass: 0
    property int fail: 0
    property var answers: ({})
    readonly property var steps: [burst, pieces, overlap, again, hang, unknown, noSocket]
    property int step: 0

    function check(name, ok, detail) {
        if (ok)
            pass++;
        else
            fail++;
        console.log((ok ? "PASS " : "FAIL ") + name + (ok ? "" : " :: " + detail));
    }
    function next() {
        if (step < steps.length)
            steps[step++]();
        else {
            console.log("DRIFT-TEST RESULT pass=" + pass + " fail=" + fail);
            Qt.exit(fail > 0 ? 1 : 0);
        }
    }
    // Runs `check` once every query in `qs` has answered (or after `ms`), then the next step,
    // unless `check` returns true: it started an `after` of its own, which goes on.
    function after(qs, ms, check) {
        const start = Date.now();
        const poll = () => {
            if (qs.every(q => !q.running) || Date.now() - start > ms) {
                if (check() !== true)
                    Qt.callLater(t.next);
            } else
                wait.createObject(t, { fn: poll });
        };
        wait.createObject(t, { fn: poll });
    }
    Component {
        id: wait
        Timer {
            property var fn
            interval: 10
            running: true
            onTriggered: {
                fn();
                destroy();
            }
        }
    }
    Component {
        id: query
        HyprQuery {
            property var got: undefined
            property double at: 0
            property int answers: 0
            onDone: r => {
                answers++;
                got = r;
                at = Date.now();
            }
        }
    }
    function make(what) {
        return query.createObject(t, { what: what, tag: "test" });
    }

    // Four docks and the bar after one workspace event: one connection, everyone their part.
    function burst() {
        const before = HyprIpc.sent;
        const docks = [0, 1, 2, 3].map(() => make(["monitors"]));
        const bar = make(["workspaces", "monitors"]);
        docks.concat([bar]).forEach(q => q.run());
        bar.run(); // asked again while open: no second ask
        after(docks.concat([bar]), 2000, () => {
            check("a burst of five queries is one request", HyprIpc.sent - before === 1, HyprIpc.sent - before);
            check("every dock gets the monitors", docks.every(q => q.got?.monitors?.[1]?.name === "DP-2" && q.got.workspaces === undefined), JSON.stringify(docks.map(q => q.got)));
            check("the bar gets workspaces and monitors", bar.got?.workspaces?.length === 3 && bar.got?.monitors?.length === 2, JSON.stringify(bar.got));
            const alone = make(["workspaces"]);
            alone.run();
            after([alone], 2000, () => check("raw text is the same in a batch and alone", alone.got?.raw?.workspaces === bar.got?.raw?.workspaces, JSON.stringify([alone.got?.raw, bar.got?.raw])));
            return true;
        });
    }

    // The fake answers "clients" in three pieces, 40 ms apart.
    function pieces() {
        const q = make(["clients", "cursorpos"]);
        q.run();
        after([q], 2000, () => check("a reply in pieces is put together", q.got?.clients?.length === 2 && q.got?.cursorpos?.x === 5, JSON.stringify(q.got)));
    }

    // "slowmonitors" answers after 300 ms: a query asked meanwhile is not held up by it.
    function overlap() {
        const slow = make(["slowmonitors"]);
        slow.run();
        const fast = make(["cursorpos"]);
        Qt.callLater(() => fast.run());
        after([slow, fast], 2000, () => {
            check("two requests at once both answer", slow.got?.slowmonitors?.length === 2 && fast.got?.cursorpos?.y === 7, JSON.stringify([slow.got, fast.got]));
            check("the fast one does not wait for the slow one", fast.at > 0 && fast.at < slow.at, fast.at + " " + slow.at);
        });
    }

    // Asked again while its request is out: a second request when the first answers, and
    // only that newer answer reaches done (a dock that came up meanwhile is in it).
    function again() {
        const before = HyprIpc.sent;
        const q = make(["slowmonitors"]);
        q.run();
        wait.createObject(t, { fn: () => q.run() });
        after([q], 3000, () => {
            check("asked again while out: two requests", HyprIpc.sent - before === 2, HyprIpc.sent - before);
            check("only the newer answer reaches done", q.answers === 1 && q.got?.slowmonitors?.length === 2, q.answers + " " + JSON.stringify(q.got));
        });
    }

    // "hang" is answered with half a JSON and never closed: null after the timeout, then fine again.
    function hang() {
        HyprIpc.timeoutMs = 300;
        const q = make(["hang"]);
        const start = Date.now();
        q.run();
        after([q], 3000, () => {
            check("a reply that never ends answers null after the timeout", q.got === null && Date.now() - start >= 290, JSON.stringify(q.got) + " " + (Date.now() - start));
            const again = make(["cursorpos"]);
            again.run();
            after([again], 2000, () => check("the next request works", again.got?.cursorpos?.x === 5, JSON.stringify(again.got)));
            return true;
        });
    }

    // Hyprland closes the connection after "unknown request": Qt reports that as an error, and
    // the socket must not be closed or deleted inside that signal (it crashed qs).
    function unknown() {
        const q = make(["monitors", "nonsense"]);
        q.run();
        after([q], 2000, () => check("an unknown request in a batch answers null", q.got === null && !q.running, JSON.stringify(q.got)));
    }

    // Hyprland restarting: no socket. Null, quickly, and no exception.
    function noSocket() {
        const real = HyprIpc.path;
        HyprIpc.path = real + ".gone";
        const q = make(["monitors"]);
        q.run();
        after([q], 2000, () => {
            check("a missing socket answers null at once", q.got === null && !q.running, JSON.stringify(q.got));
            HyprIpc.path = real;
        });
    }

    Component.onCompleted: next()
}
