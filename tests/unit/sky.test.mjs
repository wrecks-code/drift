// Unit tests for kit/services/sky.js: moon phase and names. Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const src = p => readFileSync(new URL(p, import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "").replace(/^\.import .*$/gm, "");
// One realm for the libraries, sky.js and the test's dates: the library checks `instanceof Date`.
const ctx = vm.createContext({});
vm.runInContext(src("../../kit/services/lib/astronomy.js") + "\nthis.AstronomyLib = { A };", ctx);
vm.runInContext(src("../../kit/services/lib/satellite.js") + "\nthis.SatelliteLib = { S };", ctx);
vm.runInContext(src("../../kit/services/sky.js") + "\nthis.K = { quickMoon, fullMoonName };", ctx);
const K = ctx.K;
const at = iso => vm.runInContext(`new Date("${iso}")`, ctx);

test("quickMoon: full and new moon on known dates", () => {
    const full = K.quickMoon(at("2024-01-25T17:54:00Z"));
    assert.equal(full.name, "Full Moon");
    assert.equal(full.percent, 100);
    assert.equal(K.quickMoon(at("2024-01-11T11:57:00Z")).name, "New Moon");
    assert.equal(K.quickMoon(at("2024-01-18T03:53:00Z")).name, "First Quarter");
});

test("fullMoonName: month names, Harvest and Hunter's around the equinox, Blue for a second one", () => {
    assert.equal(K.fullMoonName(at("2024-01-25T17:54:00Z")), "Wolf Moon");
    assert.equal(K.fullMoonName(at("2024-09-18T02:34:00Z")), "Harvest Moon");
    assert.equal(K.fullMoonName(at("2024-10-17T11:26:00Z")), "Hunter's Moon");
    assert.equal(K.fullMoonName(at("2023-08-31T01:35:00Z")), "Blue Moon");
});
