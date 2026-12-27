import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

// The bar's burn-in protection (surfaces/bar/bar/oled.js): the pixel-shift path.
const src = readFileSync(new URL("../../surfaces/bar/bar/oled.js", import.meta.url), "utf8").replace(/^\.pragma library$/m, "");
const O = new Function(src + "; return { shiftAt, cycle, minutes, MAX_SHIFT };")();

const path = amount => Array.from({ length: O.cycle(amount) }, (_, i) => O.shiftAt(i, amount));

test("one pixel at a time, never a jump, the path closes", () => {
    for (const amount of [1, 2, 3]) {
        const p = path(amount);
        assert.equal(p.length, 8 * amount);
        for (let i = 0; i < p.length; i++) {
            const a = p[i], b = p[(i + 1) % p.length];
            assert.equal(Math.abs(a.x - b.x) + Math.abs(a.y - b.y), 1, `amount ${amount}, step ${i}`);
            assert.ok(Math.abs(a.x) <= amount && Math.abs(a.y) <= amount);
        }
        assert.equal(new Set(p.map(o => o.x + "," + o.y)).size, p.length, "every position once a cycle");
    }
});

test("symmetric around the centre: on average nothing moved (the clock stays centred)", () => {
    for (const amount of [1, 2, 4]) {
        const p = path(amount);
        assert.equal(p.reduce((s, o) => s + o.x, 0), 0);
        assert.equal(p.reduce((s, o) => s + o.y, 0), 0);
    }
});

test("off, nonsense and too much", () => {
    assert.deepEqual(O.shiftAt(5, 0), { x: 0, y: 0 });
    assert.deepEqual(O.shiftAt(5, "x"), { x: 0, y: 0 });
    assert.equal(O.cycle(9), 8 * O.MAX_SHIFT);
    assert.deepEqual(O.shiftAt(-1, 1), O.shiftAt(7, 1), "a step below 0 counts from the end");
    assert.deepEqual(O.shiftAt(0, 1), { x: -1, y: -1 });
});

test("minutes from a stored value", () => {
    assert.equal(O.minutes(3, 1, 5), 3);
    assert.equal(O.minutes("2.4", 1, 5), 2);
    assert.equal(O.minutes(0, 1, 5), 5);
    assert.equal(O.minutes("soon", 1, 5), 5);
});
