// Unit tests for parts/quickSettings/airplane.js: airplane mode turns both radios off and brings
// back only those that were on. Fake radios; nothing touches a real device. Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const ctx = {};
vm.runInNewContext(readFileSync(new URL("../../parts/quickSettings/airplane.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "") + "\nthis.A = { active, toggle };", ctx);
const A = ctx.A;

function radios(wifi, bluetooth) {
    const r = { wifi, bluetooth, calls: [] };
    r.setWifi = on => { r.wifi = on; r.calls.push("wifi " + on); };
    r.setBluetooth = on => { r.bluetooth = on; r.calls.push("bluetooth " + on); };
    return r;
}

test("on: both radios off, what was on remembered", () => {
    const r = radios(true, true);
    const s = A.toggle(null, r);
    assert.equal(r.wifi || r.bluetooth, false);
    assert.equal(A.active(s, r), true);
    A.toggle(s, r);
    assert.equal(r.wifi && r.bluetooth, true);
});

test("off: only the radio that was on comes back", () => {
    const r = radios(true, false);
    const s = A.toggle({}, r);
    assert.equal(A.active(s, r), true);
    const back = A.toggle(s, r);
    assert.equal(r.wifi, true);
    assert.equal(r.bluetooth, false);
    assert.deepEqual(r.calls, ["wifi false", "wifi true"]);
    assert.equal(back.on, false);
});

test("a radio switched on by hand ends it", () => {
    const r = radios(false, true);
    const s = A.toggle(null, r);
    r.wifi = true;
    assert.equal(A.active(s, r), false);
    const again = A.toggle(s, r);
    assert.equal(again.on, true);
    assert.equal(r.wifi || r.bluetooth, false);
});
