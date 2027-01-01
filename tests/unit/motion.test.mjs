// Unit tests for drift/motion/motion.js (pure math, no Qt). Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const src = readFileSync(new URL("../../kit/motion/motion.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "");
const M = {};
vm.runInNewContext(src + "\nthis.M = { STYLES, MICRO, DEFAULTS, CASCADE_MS, style, styleName, speed, cascade, motion, travel, totalMs, outCubic, inOutQuad, bezier, spring, microMs, microCurve, sizeCurve, ms, reduced, cfg };", M);
const { STYLES, MICRO, DEFAULTS, style, styleName, speed, cascade, motion, totalMs, outCubic, inOutQuad, microMs, microCurve, sizeCurve, ms, reduced, cfg } = M.M;
const names = Object.keys(STYLES);

test("the styles the settings page offers all exist", () => {
    // The page's options: parts/style/part.json `settings`.
    const part = JSON.parse(readFileSync(new URL("../../parts/style/part.json", import.meta.url), "utf8"));
    const offered = part.settings.style.options.map(o => o.value);
    assert.equal(JSON.stringify(offered.sort()), JSON.stringify(names.slice().sort()));
    assert.ok(names.includes(DEFAULTS.style));
});

test("Appearance defaults.js matches the engine's defaults", () => {
    const D = {};
    vm.runInNewContext(readFileSync(new URL("../../parts/style/defaults.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "") + "\nthis.D = defaults;", D);
    assert.equal(D.D.style, DEFAULTS.style);
    assert.equal(D.D.speed, DEFAULTS.speed);
    assert.equal(D.D.cascade, DEFAULTS.cascade);
});

for (const name of names) {
    for (const entering of [true, false]) {
        test(`${name} ${entering ? "in" : "out"}: starts at 0, ends exactly at 1, finite throughout`, () => {
            const m = motion(STYLES[name], entering);
            assert.ok(m.dur > 0 && m.dur < 1500, `duration ${m.dur}`);
            assert.ok(Math.abs(m.curve(0)) < 1e-9);
            assert.equal(m.curve(m.dur), 1);
            assert.equal(m.curve(m.dur * 10), 1);
            for (let t = 0; t <= m.dur; t += 4) {
                const v = m.curve(t);
                assert.ok(Number.isFinite(v), `t=${t}`);
                // Springs may overshoot, but never wildly (Pop ~1.23).
                assert.ok(v > -0.3 && v < 1.35, `t=${t} v=${v}`);
            }
        });
    }
    test(`${name}: start scale/lift/blur are sane`, () => {
        const st = STYLES[name];
        assert.ok(st.scale >= 0.7 && st.scale <= 1.1);
        assert.ok(st.lift >= 0 && st.lift <= 60);
        assert.ok(st.blur === 0 || st.blur === 1);
        assert.ok(st.fadeIn > 0 && st.fadeOut > 0);
    });
    test(`${name}: leaving is not slower than entering (things get out of the way)`, () => {
        const st = STYLES[name];
        assert.ok(st.fadeOut <= st.fadeIn);
    });
}

test("a long way: every style arrives within half a second, a spring bounces by 120 px at most", () => {
    for (const [name, st] of Object.entries(M.STYLES)) {
        const m = M.travel(st, 2560);
        const at = Array.from({ length: Math.ceil(m.dur) + 1 }, (_, i) => m.curve(i));
        assert.ok(at.findIndex(v => v >= 0.99) <= 500, name);
        assert.ok((Math.max(...at) - 1) * 2560 <= 121, name);
        assert.equal(m.curve(m.dur), 1, name);
    }
    assert.ok(Math.max(...Array.from({ length: 700 }, (_, i) => M.travel(M.STYLES.pop, 2560).curve(i))) > 1.03);
});

test("pop overshoots and settles near 1 (the bounce)", () => {
    const m = motion(STYLES.pop, true);
    let max = 0;
    for (let t = 0; t < m.dur; t += 2) max = Math.max(max, m.curve(t));
    assert.ok(max > 1.15 && max < 1.3, `max ${max}`);
    assert.ok(Math.abs(m.curve(600) - 1) < 0.02);
});

test("bad config never breaks anything", () => {
    for (const cfg of [undefined, null, {}, { style: 42 }, { style: "nope" }, { style: "__proto__" }, { style: "toString" }])
        assert.equal(style(cfg), STYLES[DEFAULTS.style]);
    for (const [cfg, want] of [[undefined, 1], [{}, 1], [{ speed: "abc" }, 1], [{ speed: 0 }, 1], [{ speed: -50 }, 1],
                               [{ speed: "150" }, 1.5], [{ speed: 10 }, 0.25], [{ speed: 1e9 }, 4], [{ speed: Infinity }, 1], [{ speed: NaN }, 1]])
        assert.equal(speed(cfg), want, JSON.stringify(cfg));
    assert.equal(cascade({ cascade: "true" }), true);
    assert.equal(cascade({ cascade: "false" }), false);
    assert.equal(cascade(null), DEFAULTS.cascade);
});

test("totalMs covers motion, fade and cascade delay at any speed", () => {
    for (const name of names)
        for (const sp of [50, 100, 250]) {
            const cfg = { style: name, speed: sp };
            const st = style(cfg);
            const m = motion(st, true);
            assert.equal(totalMs(st, true, cfg, 96), (Math.max(m.dur, st.fadeIn) + 96) / (sp / 100));
            assert.equal(totalMs(st, false, cfg, 0), st.fadeOut / (sp / 100));
        }
});

test("outCubic clamps", () => {
    assert.equal(outCubic(-1), 0);
    assert.equal(outCubic(2), 1);
    assert.equal(outCubic(1), 1);
});

test("leaving fade keeps most of the opacity through the first third (no cut)", () => {
    assert.equal(inOutQuad(0), 0);
    assert.equal(inOutQuad(1), 1);
    assert.ok(inOutQuad(1 / 3) < 0.25, String(inOutQuad(1 / 3)));
    assert.ok(Math.abs(inOutQuad(0.5) - 0.5) < 1e-9);
    for (let x = 0; x < 1; x += 0.01) assert.ok(inOutQuad(x + 0.01) >= inOutQuad(x));
});

test("every style has a micro token, short and with a valid curve", () => {
    assert.equal(JSON.stringify(Object.keys(MICRO).sort()), JSON.stringify(names.slice().sort()));
    for (const n of names) {
        const m = MICRO[n];
        assert.ok(m.dur >= 60 && m.dur <= 260, `${n} ${m.dur}`);
        assert.ok(m.dur < Math.max(motion(STYLES[n], true).dur, STYLES[n].fadeIn) + 1, `${n} micro not shorter than its entrance`);
        assert.equal(m.bez.length, 4);
        assert.ok(m.bez[0] >= 0 && m.bez[0] <= 1 && m.bez[2] >= 0 && m.bez[2] <= 1, "x control points must stay in 0..1");
        const c = microCurve({ style: n });
        assert.equal(JSON.stringify(c.slice(4)), "[1,1]");
    }
});

test("sizeCurve: the micro curve that never runs past its end", () => {
    for (const n of Object.keys(MICRO)) {
        const c = sizeCurve({ style: n });
        assert.ok(c[1] <= 1 && c[3] <= 1, `${n} ${c}`);
        assert.equal(c[0], MICRO[n].bez[0]);
        assert.equal(JSON.stringify(c.slice(4)), "[1,1]");
    }
    assert.ok(microCurve({ style: "pop" })[1] > 1, "pop's own micro curve overshoots");
});

test("micro and choreography durations follow speed", () => {
    assert.equal(microMs({ style: "pop", speed: 200 }), 100);
    assert.equal(microMs({ style: "pop", speed: 50 }), 400);
    assert.equal(ms({ speed: 200 }, 320), 160);
    assert.equal(ms({ speed: "junk" }, 320), 320);
});

test("reduce motion = fade, no cascade, everywhere", () => {
    const cfg = { style: "pop", cascade: true, reduceMotion: true };
    assert.ok(reduced(cfg));
    assert.equal(style(cfg), STYLES.fade);
    assert.equal(styleName(cfg), "fade");
    assert.equal(cascade(cfg), false);
    assert.equal(microMs(cfg), MICRO.fade.dur);
    assert.ok(!reduced({ reduceMotion: false }) && !reduced(null));
    assert.equal(styleName({ style: "__proto__" }), DEFAULTS.style);
});

test("cfg adds the host's reduce-motion to the style settings", () => {
    assert.equal(JSON.stringify(cfg({ style: "glide" }, true)), JSON.stringify({ style: "glide", reduceMotion: true }));
    assert.equal(JSON.stringify(cfg(undefined, false)), JSON.stringify({ reduceMotion: false }));
    assert.equal(reduced(cfg({}, true)), true);
});
