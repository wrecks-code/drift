import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

// The battery's time left (kit/services/power.js timeLeft), in the kit's duration words.
const read = path => readFileSync(new URL(path, import.meta.url), "utf8").replace(/^\.pragma library$/m, "").replace(/^\.import .*$/gm, "");
const Dur = new Function(read("../../kit/bar/duration.js") + "; return { spoken };")();
const P = new Function("Dur", read("../../kit/services/power.js") + "; return { timeLeft, batteryLineWithTime };")(Dur);
const on = extra => Object.assign({ available: true, level: 64, charging: false, pluggedIn: false }, extra || {});

test("on battery: the time to empty", () => {
    assert.equal(P.timeLeft(on(), 7800, 0), "2 h 10 min left");
    assert.equal(P.timeLeft(on(), 1500, 0), "25 min left");
});

test("charging: the time to full", () => {
    assert.equal(P.timeLeft(on({ charging: true, pluggedIn: true }), 0, 2400), "full in 40 min");
});

test("nothing when UPower can't tell, or plugged in and not charging, or no battery", () => {
    assert.equal(P.timeLeft(on(), 0, 0), "");
    assert.equal(P.timeLeft(on({ charging: true, pluggedIn: true }), 7800, 0), "");
    assert.equal(P.timeLeft(on({ pluggedIn: true }), 7800, 2400), "");
    assert.equal(P.timeLeft({ available: false }, 7800, 0), "");
});

test("the battery line carries it", () => {
    assert.equal(P.batteryLineWithTime(on(), false, 7800, 0), "64% · on battery · 2 h 10 min left");
    assert.equal(P.batteryLineWithTime(on(), false, 0, 0), "64% · on battery");
    assert.equal(P.batteryLineWithTime(on({ charging: true, pluggedIn: true }), false, 0, 2400), "64% · charging · full in 40 min");
});
