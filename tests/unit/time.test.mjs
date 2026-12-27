// Unit tests for parts/time/time.js, the logic of drift · Time. Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const ctx = {};
vm.runInNewContext(readFileSync(new URL("../../parts/time/time.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "") + "\nthis.T = { split, widest, slots };", ctx);
const T = ctx.T;

test("split: the pivot is the middle colon, or the middle segment", () => {
    const s = t => { const p = T.split(t); return [p.left, p.pivot, p.right]; };
    assert.deepEqual(s("14:10"), ["14", ":", "10"]);
    assert.deepEqual(s("2:05 PM"), ["2", ":", "05 PM"]);
    assert.deepEqual(s("14:10:59"), ["14:", "10", ":59"]);
    assert.deepEqual(s("1410"), ["", "1410", ""]);
    for (const t of ["14:10", "2:05 PM", "14:10:59", "1410"]) {
        const p = T.split(t);
        assert.equal(p.left + p.pivot + p.right, t);
    }
});

test("widest: digits swapped for the widest one, the rest kept", () => {
    assert.equal(T.widest("2:05 PM", "8"), "8:88 PM");
});

test("slots: both sides as wide as the wider, sized for the widest digits", () => {
    assert.deepEqual({ ...T.slots({ left: 18, right: 21, pivot: 4, leftWidest: 20, rightWidest: 20, pivotWidest: 4 }) }, { side: 21, pivot: 4 });
    assert.deepEqual({ ...T.slots({ left: 10, right: 30, pivot: 4, leftWidest: 22, rightWidest: 33, pivotWidest: 4 }) }, { side: 33, pivot: 4 });
});
