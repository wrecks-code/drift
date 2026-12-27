// Unit tests for kit/qs/valuekeys.js: the one key table of segments and sliders. Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const Qt = { Key_Up: 3, Key_Down: 4, Key_Left: 5, Key_Right: 6, Key_Home: 9, Key_End: 10, Key_A: 11 };
const ctx = { Qt };
vm.runInNewContext(readFileSync(new URL("../../kit/qs/valuekeys.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "") + "\nthis.K = { segment, slider };", ctx);
const { segment, slider } = ctx.K;

test("segments: Left and Right step and stop at the ends, Home and End jump", () => {
    assert.equal(segment(Qt.Key_Left, 2, 4), 1);
    assert.equal(segment(Qt.Key_Left, 0, 4), 0);
    assert.equal(segment(Qt.Key_Right, 3, 4), 3);
    assert.equal(segment(Qt.Key_Right, 1, 4), 2);
    assert.equal(segment(Qt.Key_Home, 2, 4), 0);
    assert.equal(segment(Qt.Key_End, 1, 4), 3);
    assert.equal(segment(Qt.Key_A, 1, 4), -1);
    assert.equal(segment(Qt.Key_Up, 1, 4), -1);
    assert.equal(segment(Qt.Key_End, 0, 0), -1);
});

test("sliders: Left and Right step, Up and Down only where asked, Home and End to the ends", () => {
    assert.equal(slider(Qt.Key_Right, 5, 0, 10, 2, false), 7);
    assert.equal(slider(Qt.Key_Left, 5, 0, 10, 2, false), 3);
    assert.ok(isNaN(slider(Qt.Key_Up, 5, 0, 10, 2, false)));
    assert.equal(slider(Qt.Key_Up, 5, 0, 10, 2, true), 7);
    assert.equal(slider(Qt.Key_Down, 5, 0, 10, 2, true), 3);
    assert.equal(slider(Qt.Key_Home, 5, 1, 10, 2, true), 1);
    assert.equal(slider(Qt.Key_End, 5, 1, 10, 2, true), 10);
    assert.ok(isNaN(slider(Qt.Key_A, 5, 0, 10, 2, true)));
});
