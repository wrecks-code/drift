// Unit tests for kit/bar/dwell.js (when Performance Monitor and Network Traffic come and go) and
// kit/services/traffic.js + parts/networkTraffic/net.js (rates, upload line, numbers). Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const units = readFileSync(new URL("../../kit/bar/units.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "") + "\nvar Units = { percent, bytes, short, number, rate, pending };\n";
// A `.import` of kit/bar/units.js (net.js) is resolved by QML; here its source comes first.
const load = (path, names) => {
    const ctx = {};
    vm.runInNewContext("var Units = (function () { " + units + " return Units; })();\n" + readFileSync(new URL(path, import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "").replace(/^\.import .*$/gm, "") + `\nthis.X = { ${names} };`, ctx);
    return ctx.X;
};
const D = load("../../kit/bar/dwell.js", "step, shown");
const T = Object.assign({}, load("../../kit/services/traffic.js", "totals, rates"), load("../../parts/networkTraffic/net.js", "uploadAbove, fmt, kbToMbit"));

// One sample a second; `pattern` is above (1) or not (0) per second; returns shown per second.
function run(pattern, after = 8, hold = 6000, tolerate = 0) {
    let st = null;
    return pattern.map((above, i) => {
        st = D.step(st, above === 1, after, i * 1000, hold, tolerate);
        return D.shown(st, i * 1000, hold) ? 1 : 0;
    });
}

// Performance Monitor's top app: the key shown per sample, for the key on top per sample.
const A = load("../../parts/performanceMonitor/topapp.js", "step");
const icons = tops => {
    let st = null;
    return tops.split("").map(k => {
        st = A.step(st, k === "-" ? null : { key: k, pid: 1, raw: k });
        return st ? st.key : "-";
    }).join("");
};

test("top app: the first one shows at once, a spike or two apps taking turns change nothing", () => {
    assert.equal(icons("-aabaa"), "-aaaaa");
    assert.equal(icons("abababab"), "aaaaaaaa");
    assert.equal(icons("a--a"), "aaaa");
});

test("top app: another app takes over after three samples in a row, whoever is on top then", () => {
    assert.equal(icons("abbbb"), "aaabb");
    assert.equal(icons("abcbcbc"), "aaabbbb");
    assert.equal(icons("a---"), "aaa-");
});

test("top app: another program of the same app is no change", () => {
    const st = A.step({ key: "a", pid: 1, raw: "a", behind: 2 }, { key: "a-helper", pid: 2, raw: "a-helper", programs: ["a-helper", "a"] });
    assert.equal([st.key, st.pid, st.behind].join(), "a-helper,2,0");
});

test("dwell: a burst shorter than the dwell never shows", () => {
    assert.deepEqual(run([1, 1, 0, 1, 1, 0, 1], 3), [0, 0, 0, 0, 0, 0, 0]);
});

test("dwell: shows on the dwell-th sample, stays while above, holds after it drops", () => {
    assert.deepEqual(run([1, 1, 1, 1, 0, 0, 0, 0], 3, 3000), [0, 0, 1, 1, 1, 1, 0, 0]);
});

test("dwell: a dip inside the hold doesn't restart the dwell", () => {
    assert.deepEqual(run([1, 1, 0, 1, 0, 0, 0], 2, 3000), [0, 1, 1, 1, 1, 1, 0]);
});

test("dwell: a load hovering around the line shows once and stays, a lone spike never shows", () => {
    assert.deepEqual(run([1, 0, 1, 0, 1, 0, 0, 0, 0, 0, 0, 0], 2, 3000, 1), [0, 0, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0]);
    assert.deepEqual(run([0, 0, 1, 0, 0, 0, 1, 0, 0], 2, 3000, 1), [0, 0, 0, 0, 0, 0, 0, 0, 0]);
});

test("dwell: null state is hidden", () => {
    assert.equal(D.shown(null, 5000, 6000), false);
});

const dev = (rx, tx, tunnelRx = 0) => `Inter-|   Receive |  Transmit
 face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed
    lo: 999 1 0 0 0 0 0 0 999 1 0 0 0 0 0 0
wlp9s0: ${rx} 10 0 0 0 0 0 0 ${tx} 10 0 0 0 0 0 0
wg0-mullvad: ${tunnelRx} 5 0 0 0 0 0 0 ${tunnelRx} 5 0 0 0 0 0 0`;

test("traffic: physical interfaces only, the tunnel doesn't count twice", () => {
    assert.deepEqual({ ...T.totals(dev(1000, 200, 900)) }, { rx: 1000, tx: 200 });
});

test("traffic: rates in Mbit/s, none after a counter reset", () => {
    const r = T.rates({ t: 0, rx: 0, tx: 0 }, { t: 1000, rx: 5e6, tx: 1e6 });
    assert.equal(r.down, 40);
    assert.equal(r.up, 8);
    assert.equal(T.rates(null, { t: 0, rx: 1, tx: 1 }), null);
    assert.equal(T.rates({ t: 0, rx: 10, tx: 10 }, { t: 1000, rx: 5, tx: 20 }), null);
});

test("traffic: ACKs of a big download are not an upload", () => {
    assert.equal(T.uploadAbove(5.6, 320, 2), false);
    assert.equal(T.uploadAbove(20, 320, 2), true);
    assert.equal(T.uploadAbove(1, 0, 2), false);
});
