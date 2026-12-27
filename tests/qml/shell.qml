import QtQuick
import Quickshell
import "motion"
import "qs" as Kit
import "motion/motion.js" as M

// Headless tests for Appear + DriftReveal in real Quickshell (no windows), and kit/qs KeyedModel
// and KeyedColumn.
// Run: qs -p tests/qml/shell.qml  (or `drift test`)
ShellRoot {

    TestRun {
        id: run
        // Each step waits for its condition; past this it runs anyway, so its checks fail.
        patience: 8000
    }
    Item {
        id: t
        property var log: []
        function check(name, ok, info) {
            run.check(name, ok, info);
        }

        // Each step: [delay ms, fn]. Runs in order.

        property var settledLog: []
        property real t0: 0
        property real maxP: 0
        property real lastP: 0
        property real maxJump: 0

        // LaunchPulse: the launch choreography (launcher favourites + result rows).
        property real lpMax: 1
        property var lpDone: ({})
        LaunchPulse {
            id: lpA
            onSChanged: if (s > t.lpMax) t.lpMax = s
            onDone: t.lpDone["a"] = Date.now() - t.t0
        }
        LaunchPulse {
            id: lpFast
            cfg: ({ speed: 200 })
            onDone: t.lpDone["fast"] = Date.now() - t.t0
        }
        LaunchPulse {
            id: lpCalm
            cfg: ({ reduceMotion: true })
            onSChanged: if (s !== 1) t.lpDone["calmScaled"] = s
            onDone: t.lpDone["calm"] = Date.now() - t.t0
        }

        Appear {
            id: pop
            cfg: ({ style: "pop" })
            onSettled: s => t.settledLog.push(["pop", s, Date.now() - t.t0])
            onPChanged: {
                t.maxP = Math.max(t.maxP, p);
                t.maxJump = Math.max(t.maxJump, Math.abs(p - t.lastP));
                t.lastP = p;
            }
        }
        Appear {
            id: fast
            cfg: ({ style: "glide", speed: 200 })
            onSettled: s => t.settledLog.push(["fast", s, Date.now() - t.t0])
        }
        // When the cascaded one first moved, from t0: its delay is measured, not sampled at a fixed time.
        property real cascMoved: -1
        Appear {
            id: casc
            cfg: ({ style: "snappy", cascade: true })
            index: 4
            onPChanged: if (p > 0 && t.cascMoved < 0) t.cascMoved = Date.now() - t.t0
        }
        Appear {
            id: bad
            cfg: ({ style: {}, speed: "fast", cascade: "maybe" })
            onSettled: s => t.settledLog.push(["bad", s, Date.now() - t.t0])
        }
        Appear {
            id: stalled
            cfg: ({ style: "spring" })
            onSettled: s => t.settledLog.push(["stalled", s, Date.now() - t.t0])
        }
        // When slowOut's leave faded below 0.05, from t0 (measured on its frames).
        property real slowOutFaded: -1
        Appear {
            id: slowOut
            cfg: ({ style: "pop" })
            leaveScale: 2.5
            onSettled: s => t.settledLog.push(["slowOut", s, Date.now() - t.t0])
            onOChanged: if (!shown && o <= 0.05 && t.slowOutFaded < 0) t.slowOutFaded = Date.now() - t.t0
        }
        // What a frame of focusA showed on the way in and out (seen on any frame, not at a fixed time).
        property bool focusBlurredVisible: false
        property bool focusBlurredLeaving: false
        Appear {
            id: focusA
            cfg: ({ style: "focus" })
            onOChanged: {
                if (shown && blur > 0.25 && o > 0.6)
                    t.focusBlurredVisible = true;
                if (!shown && present && blur > 0.1)
                    t.focusBlurredLeaving = true;
            }
        }
        Appear {
            id: early
            shown: true
            cfg: ({ style: "pop" })
        }

        // KeepAlive: the repaint dot animates only while running (a broken binding leaves it
        // standing still).
        // Held: follows while `when`, keeps the last value after, also when the change that
        // turns `when` off delivers the empty value first.
        property var heldList: ["a", "b"]
        Held {
            id: hList
            value: t.heldList
            when: t.heldList.length > 0
        }
        property int heldN: 1
        property bool heldOpen: true
        Held {
            id: hN
            value: t.heldN
            when: t.heldOpen
        }

        property var kaSeen: ({})
        KeepAlive {
            id: kaOn
            running: true
            onOpacityChanged: t.kaSeen["on"] = (t.kaSeen["on"] ?? 0) + 1
        }
        KeepAlive {
            id: kaOff
            onOpacityChanged: t.kaSeen["off"] = (t.kaSeen["off"] ?? 0) + 1
        }
        // It runs only while something moves, and `settle` ms after a kick or a stop.
        KeepAlive {
            id: kaKick
            settle: 150
        }
        KeepAlive {
            id: kaStop
            settle: 150
            running: true
        }

        property int comingCount: 0
        property int goneCount: 0
        DriftReveal {
            id: rev
            shown: false
            cfg: ({ style: "pop" })
            onComing: t.comingCount++
            onGone: t.goneCount++
            Item {
                implicitWidth: 120
                implicitHeight: 20
            }
        }

        function settledOf(name) {
            return settledLog.filter(x => x[0] === name);
        }

        // KeyedModel: a delegate per key that stays, rows moved and marked leaving.
        property int kmMade: 0
        property var kmFirst: ({})
        Kit.KeyedModel {
            id: km
            key: v => v.id
        }
        Kit.KeyedModel {
            id: kmNow
            keepLeaving: false
        }
        Repeater {
            id: kmRep
            model: km
            delegate: Item {
                required property string key
                required property bool leaving
                Component.onCompleted: {
                    t.kmMade++;
                    if (!t.kmFirst[key])
                        t.kmFirst[key] = this;
                }
            }
        }
        // KeyedColumn: two rows there when it is made, a third later.
        Kit.KeyedColumn {
            id: kc
            width: 100
            source: ["a", "b"]
            delegate: Item {
                required property var modelData
                height: 20
            }
        }
        function kcHeights() {
            return Array.from(kc.children).filter(c => c.item).map(c => c.height).join();
        }
        function kmKeys(m) {
            const out = [];
            for (let i = 0; i < m.count; i++)
                out.push(m.get(i).key + (m.get(i).leaving ? "~" : ""));
            return out.join(",");
        }
        function kmSame() {
            for (let i = 0; i < kmRep.count; i++)
                if (kmFirst[kmRep.itemAt(i).key] !== kmRep.itemAt(i))
                    return false;
            return true;
        }

        Component.onCompleted: run.steps([
            () => t.check("KeyedColumn: the rows there from the start are in place at once", t.kcHeights() === "20,20", t.kcHeights()),
            [() => kc._ready, () => {
                kc.source = ["a", "b", "c"];
                t.check("KeyedColumn: a later row starts at no height", t.kcHeights() === "20,20,0" || t.kcHeights() === "20,20", t.kcHeights());
            }],
            // The third has grown in: by then a first row that folds away is gone.
            [() => t.kcHeights().split(",")[2] === "20", () => t.check("KeyedColumn: the first rows stay, a later one grows in", t.kcHeights() === "20,20,20", t.kcHeights())],
            () => {
                t.check("created hidden: p=o=0, not present", pop.p === 0 && pop.o === 0 && !pop.present);
                t.check("created shown: lands at 1 without animating", early.p === 1 && early.o === 1 && early.present && !early.running);
                t.check("DriftReveal created hidden has width 0", rev.implicitWidth === 0 && rev.natW === 120);
                t.t0 = Date.now();
                pop.shown = true;
                fast.shown = true;
                casc.shown = true;
                bad.shown = true;
                rev.shown = true;
                t.check("present as soon as shown", pop.present && rev.present);
                t.check("DriftReveal emits coming on show", t.comingCount === 1);
            },
            [() => pop.p > 0.1 && casc.p > 0, () => {
                t.check("cascade: index 4 waits its delay before it moves", t.cascMoved >= 4 * M.CASCADE_MS - 5, t.cascMoved);
                t.check("pop moving before the cascaded one", pop.p > 0.1, pop.p);
            }],
            // Pop's spring needs ~935 ms to settle (M.totalMs): wait for every one to settle, the times
            // they took are checked from the log.
            [() => ["pop", "fast", "bad"].every(n => t.settledOf(n).length === 1) && casc.p === 1 && rev.implicitWidth === 120, () => {
                const ps = t.settledOf("pop"), fs = t.settledOf("fast"), bs = t.settledOf("bad");
                t.check("pop settled in", ps.length === 1 && ps[0][1] === true, JSON.stringify(ps));
                t.check("pop ends exactly at 1", pop.p === 1 && pop.o === 1 && !pop.running);
                t.check("pop overshot (bounce)", t.maxP > 1.1, t.maxP);
                t.check("no frame jumps (max step < 0.35)", t.maxJump < 0.35, t.maxJump);
                t.check("speed 200% settles in about half time", fs.length === 1 && fs[0][2] < 260, JSON.stringify(fs));
                t.check("garbage config still settles", bs.length === 1 && bs[0][1] === true && bad.p === 1);
                t.check("cascade item arrived", casc.p === 1);
                t.check("DriftReveal full width when shown", rev.implicitWidth === 120, rev.implicitWidth);
                t.check("scale 1 at rest", Math.abs(pop.s - 1) < 1e-9);
            }],
            [10, () => {
                // Reverse half-way: continues from where it is, no jump.
                t.settledLog = [];
                t.t0 = Date.now();
                pop.shown = false;
                casc.shown = false;
                rev.shown = false;
            }],
            [() => pop.o < 1, () => {
                t.check("cascade never delays leaving", casc.o < 1, casc.o);
                const before = pop.o;
                t.lastP = pop.p;
                t.maxJump = 0;
                pop.shown = true;
                t.check("reversal keeps current opacity", Math.abs(pop.o - before) < 0.05, before + " -> " + pop.o);
            }],
            [() => pop.p === 1 && pop.o === 1 && !casc.present && t.goneCount === 1, () => {
                t.check("reversal: no jump", t.maxJump < 0.35, t.maxJump);
                t.check("reversal ends shown", pop.p === 1 && pop.o === 1);
                t.check("casc left: not present", !casc.present && casc.o === 0);
                t.check("DriftReveal gone after leaving", t.goneCount === 1 && rev.implicitWidth === 0 && !rev.present, t.goneCount + "/" + rev.implicitWidth);
                // Watchdog: frames stop mid-run (compositor stopped repainting).
                t.t0 = Date.now();
                stalled.shown = true;
                stalled._frames.running = false;
            }],
            // step-exempt: the stalled run must NOT land in its first 300 ms
            [300, () => {
                t.check("stalled: still not landed at 300 ms", stalled.p < 1, stalled.p);
            }],
            [() => t.settledOf("stalled").length === 1, () => {
                const ss = t.settledOf("stalled");
                t.check("watchdog lands the end state", stalled.p === 1 && stalled.o === 1 && ss.length === 1, JSON.stringify(ss) + " p=" + stalled.p);
                t.check("watchdog fires within duration + 400 ms", ss.length === 1 && ss[0][2] < 1250, ss.length ? ss[0][2] : -1);
                stalled.shown = false;
                stalled._frames.running = false;
            }],
            [() => !stalled.present, () => {
                t.check("watchdog lands hidden too", stalled.o === 0 && !stalled.present);
            }],
            [630, () => {
                slowOut.finish();
                slowOut.shown = true;
                slowOut.finish();
                t.settledLog = [];
                t.slowOutFaded = -1;
                t.t0 = Date.now();
                slowOut.shown = false;
            }],
            [400, () => {
                focusA.shown = true;
            }],
            [() => focusA.blur === 0 && focusA.o === 1, () => {
                t.check("focus: still visibly blurred while already mostly visible", t.focusBlurredVisible);
                t.check("focus: sharp at rest", focusA.blur === 0, focusA.blur);
                focusA.shown = false;
            }],
            [() => !focusA.present, () => {
                t.check("focus: blurs while leaving", t.focusBlurredLeaving);
            }],
            [() => !focusA.present && t.settledOf("slowOut").length === 1, () => {
                t.check("focus: hidden = fully blurred, gone", focusA.blur === 1 && !focusA.present, focusA.blur);
                const ss = t.settledOf("slowOut");
                t.check("leaveScale 2.5: still visible after 200 ms (Pop alone is gone at ~140)", t.slowOutFaded >= 200, t.slowOutFaded);
                t.check("leaveScale 2.5: gone by ~350 ms + slack", !slowOut.present && ss.length === 1 && ss[0][2] < 650, JSON.stringify(ss));
            }],
            // Each held step in a later pass than the one before: nothing to wait for but the pass.
            [() => true, () => {
                t.heldList = ["a", "b", "c"];
                t.check("held: follows while when", hList.kept.join() === "a,b,c", hList.kept);
                t.heldList = [];
                t.check("held: the emptied list keeps its last rows", hList.kept.join() === "a,b,c", hList.kept);
                t.heldOpen = false;
                t.heldN = 2;
                t.check("held: off, a new value is not taken", hN.kept === 1, hN.kept);
            }],
            [() => true, () => {
                t.heldOpen = true;
                t.check("held: on again takes the value", hN.kept === 2, hN.kept);
            }],
            [() => true, () => {
                t.heldN = 5;
                t.heldOpen = false;
                t.check("held: value first, then off in the same pass: back to the one before", hN.kept === 2, hN.kept);
            }],
            [() => true, () => {
                t.heldOpen = true;
                t.heldN = 6;
            }],
            [() => true, () => {
                t.heldN = 7;
                t.check("held: a later pass follows as before", hN.kept === 7, hN.kept);
            }],
            [50, () => {
                t.lpDone = {};
                t.t0 = Date.now();
                lpA.start();
                lpFast.start();
                lpCalm.start();
            }],
            [() => t.lpDone.a !== undefined && t.lpDone.fast !== undefined && t.lpDone.calm !== undefined && !lpA.running, () => {
                t.check("launch pulse: fast (200%) done by 300 ms", t.lpDone.fast < 300, JSON.stringify(t.lpDone));
                t.check("launch pulse: normal still running at 300 ms", t.lpDone.a >= 300, JSON.stringify(t.lpDone));
                t.check("launch pulse: normal done in ~460 ms", t.lpDone.a !== undefined && t.lpDone.a > 400 && t.lpDone.a < 700, JSON.stringify(t.lpDone));
                t.check("launch pulse: peaked then grew to 1.6, faded out", t.lpMax > 1.55 && lpA.o === 0, t.lpMax + " o " + lpA.o);
                t.check("launch pulse: reduce motion only fades (no scale)", t.lpDone.calm !== undefined && t.lpDone.calmScaled === undefined && lpCalm.o === 0, JSON.stringify(t.lpDone));
                lpA.reset();
                t.check("launch pulse: reset restores s=o=1", lpA.s === 1 && lpA.o === 1 && !lpA.running);
                t.check("keep-alive: running dot changes every frame", (t.kaSeen.on ?? 0) > 10, JSON.stringify(t.kaSeen));
                t.check("keep-alive: stopped dot stays still", (t.kaSeen.off ?? 0) === 0, JSON.stringify(t.kaSeen));
                t.check("keep-alive: 1 px, nearly invisible", kaOn.width === 1 && kaOn.height === 1 && kaOn.opacity < 0.01);
                t.check("keep-alive: idle until kicked", !kaKick.active);
                kaKick.kick();
                t.check("keep-alive: a kick runs it", kaKick.active);
                kaStop.running = false;
                t.check("keep-alive: holds a moment after a move ends", kaStop.active);
            }],
            [() => !kaKick.active && !kaStop.active, () => {
                t.check("keep-alive: still again after the settle time", !kaKick.active && !kaStop.active);
                km.source = [{ id: 1, n: "a" }, { id: 2, n: "b" }, { id: 3, n: "c" }];
                t.check("keyed: a row and a delegate per key", t.kmKeys(km) === "1,2,3" && t.kmMade === 3 && km.live === 3, t.kmKeys(km) + " made " + t.kmMade);
                km.source = [{ id: 1, n: "a" }, { id: 2, n: "b" }, { id: 3, n: "c" }, { id: 4, n: "d" }];
                t.check("keyed: one more makes one delegate, the others stay", t.kmMade === 4 && t.kmSame(), "made " + t.kmMade);
                t.check("keyed: values follow the source", km.values["4"]?.n === "d");
                km.source = [{ id: 1 }, { id: 3 }, { id: 4 }];
                t.check("keyed: one that goes is marked leaving and keeps its place", t.kmKeys(km) === "1,2~,3,4" && km.live === 3 && km.values["2"]?.n === "b", t.kmKeys(km));
                km.source = [{ id: 1 }, { id: 2, n: "b2" }, { id: 3 }, { id: 4 }];
                t.check("keyed: one that comes back while leaving stays in its row", t.kmKeys(km) === "1,2,3,4" && t.kmMade === 4 && km.values["2"].n === "b2", t.kmKeys(km));
                km.source = [{ id: 1 }, { id: 3 }, { id: 4 }];
                km.done(2);
                t.check("keyed: done() takes the leaving row away", t.kmKeys(km) === "1,3,4" && km.values["2"] === undefined, t.kmKeys(km));
                km.done(3);
                t.check("keyed: done() on a row that is not leaving does nothing", t.kmKeys(km) === "1,3,4");
                km.source = [{ id: 4 }, { id: 1 }, { id: 3 }, { id: 5 }];
                t.check("keyed: a new order moves the rows, no delegate made again", t.kmKeys(km) === "4,1,3,5" && t.kmMade === 5 && t.kmSame(), t.kmKeys(km) + " made " + t.kmMade);
                km.source = [{ id: 5 }, { id: 4 }];
                t.check("keyed: leaving rows stay where they were among the others", t.kmKeys(km) === "5,4,1~,3~", t.kmKeys(km));
                kmNow.source = ["x", "y", "y", "z"];
                t.check("keyed: a key twice is one row", t.kmKeys(kmNow) === "x,y,z");
                kmNow.source = ["z", "x"];
                t.check("keyed: keepLeaving false takes a row away at once", t.kmKeys(kmNow) === "z,x" && kmNow.live === 2, t.kmKeys(kmNow));
            }]
        ])
    }
}
