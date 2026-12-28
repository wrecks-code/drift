import QtQuick

// One headless test run: check, done, waitFor, steps, and one result line.
// The runner copies this file next to the test (as Shot.qml): `TestRun { id: run }`.
//
// A fixed wait before a check flakes when other runs load the machine: a check
// waits for what it checks (`waitFor(cond, then)`), and a pass goes on at once. A plain number of
// milliseconds is only for letting time pass before checking that something did NOT happen (with
// `// step-exempt: <why>`); a moment when something was so is measured on its frames or its
// signal (when it moved, faded, finished) and checked once it is over, never sampled after a
// fixed time. `drift lint` reads the first element of every step.
Item {
    id: run

    property int pass: 0
    property int fail: 0
    // How long waitFor waits before it runs `then` anyway, so the check in it fails, not the suite's timeout.
    property int patience: 20000
    property var queue: []
    property int stepCount: 0
    // Called after the last step instead of the result line, if set; true when it took over (a
    // test that reloads first and reports from its next generation).
    property var finishing: null

    function check(name, ok, info) {
        if (ok) {
            pass++;
        } else {
            fail++;
            console.log("DRIFT-TEST FAIL " + name + (info !== undefined ? " (" + (typeof info === "string" ? info : JSON.stringify(info)) + ")" : ""));
        }
    }

    // Without a window Qt lays a Row or Column out only as it is made: this does it now, from the inside out.
    function layOut(item) {
        Array.from(item?.children ?? []).forEach(layOut);
        item?.forceLayout?.();
    }

    // The result line, and the exit code (1 on any failure).
    function done() {
        if (finishing && finishing())
            return;
        console.log("DRIFT-TEST RESULT pass=" + pass + " fail=" + fail);
        Qt.exit(fail > 0 ? 1 : 0);
    }

    // `then(came)` once `cond()` holds (looked at every 50 ms), or after `ms` (default: patience) without it.
    // A throw in cond counts as not yet; one in then is a failed check, and the run goes on.
    function waitFor(cond, then, ms) {
        const w = waiter.createObject(run, {
            cond: cond,
            then: then,
            deadline: Date.now() + (ms ?? patience)
        });
        w.start();
        return w;
    }

    // Steps one after the other: [cond, fn] runs fn once cond() holds (waitFor), [ms, fn] after ms
    // milliseconds (only for "nothing happened"), fn alone at once. done() after the last. A condition
    // that never holds is a failed check, whatever fn finds: else every run waits its time out unseen.
    function steps(list) {
        queue = list.slice();
        stepCount = list.length;
        next();
    }
    function next() {
        if (queue.length === 0)
            return done();
        const s = queue.shift();
        const fn = typeof s === "function" ? s : s[1];
        const nth = stepCount - queue.length;
        const go = came => {
            if (typeof s[0] === "function" && !came)
                check("step " + nth + " of " + stepCount + ": what it waits for comes", false);
            try {
                fn();
            } catch (e) {
                check("exception", false, String(e));
            }
            next();
        };
        if (typeof s === "function")
            go(true);
        else if (typeof s[0] === "function")
            waitFor(s[0], go);
        else
            waitFor(() => false, go, s[0]);
    }

    Component {
        id: waiter
        Timer {
            property var cond: null
            property var then: null
            property real deadline: 0
            interval: 50
            repeat: true
            onTriggered: {
                let ok = false;
                try {
                    ok = cond();
                } catch (e) {}
                if (!ok && Date.now() < deadline)
                    return;
                stop();
                try {
                    then(ok);
                } catch (e) {
                    run.check("exception", false, String(e));
                }
                destroy();
            }
        }
    }
}
