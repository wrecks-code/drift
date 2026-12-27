// Unit tests for kit/qs/listkeys.js: the one key table for every surface with a list or grid
// (STANDARDS → Behaviour), one test per row of the table. Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const Qt = { Key_Tab: 1, Key_Backtab: 2, Key_Up: 3, Key_Down: 4, Key_Left: 5, Key_Right: 6, Key_PageUp: 7, Key_PageDown: 8, Key_Home: 9, Key_End: 10, Key_A: 11,
             ShiftModifier: 0x02000000, ControlModifier: 0x04000000 };
const ctx = { Qt };
vm.runInNewContext(readFileSync(new URL("../../kit/qs/listkeys.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "") + "\nthis.K = { target, wrap, PAGE };", ctx);
const { target, wrap, PAGE } = ctx.K;
// Seven entries; in a grid, three to a column (the overview).
const at = (key, selected, more = {}) => target(Object.assign({ key: Qt[key], selected, count: 7 }, more));
const sel = (key, selected, more) => at(key, selected, more)?.select;

test("Tab, Down: the next entry, round from the last to the first", () => {
    assert.equal(sel("Key_Tab", 2), 3);
    assert.equal(sel("Key_Down", 2), 3);
    assert.equal(sel("Key_Tab", 6), 0);
    assert.equal(sel("Key_Down", 6), 0);
    assert.equal(at("Key_Down", 2).by, 1);
    assert.equal(sel("Key_Down", -1), 0, "from nothing selected: the first");
});

test("Shift+Tab, Up: the entry before, round from the first to the last", () => {
    assert.equal(sel("Key_Backtab", 2), 1);
    assert.equal(sel("Key_Tab", 2, { modifiers: Qt.ShiftModifier }), 1);
    assert.equal(sel("Key_Up", 0), 6);
    assert.equal(at("Key_Up", 3).by, -1);
    assert.equal(sel("Key_Up", -1), 6, "from nothing selected: the last");
});

test("Page Down / Page Up: one page on / back, stopping at the ends", () => {
    assert.equal(PAGE, 6, "six rows in a list");
    assert.equal(sel("Key_PageDown", 0, { count: 20 }), 6);
    assert.equal(sel("Key_PageDown", 17, { count: 20 }), 19);
    assert.equal(sel("Key_PageUp", 3, { count: 20 }), 0);
    // A grid: a column of three (overview) or a row (switcher); a short menu: the whole of it (power).
    assert.equal(sel("Key_PageDown", 1, { page: 3 }), 4);
    assert.equal(sel("Key_PageDown", 1, { page: 7 }), 6);
    assert.equal(sel("Key_PageUp", 5, { page: 7 }), 0);
    assert.equal(sel("Key_PageDown", -1, { count: 20 }), 6, "from nothing selected: from the first");
});

test("Home / End: the first / last entry", () => {
    assert.equal(sel("Key_Home", 4), 0);
    assert.equal(sel("Key_End", 1), 6);
    assert.equal(at("Key_End", 1).kind, "end");
});

test("Left / Right: a column in a grid, stopping at the ends; entries side by side step; else the surface's", () => {
    assert.equal(sel("Key_Right", 1, { column: 3 }), 4);
    assert.equal(sel("Key_Right", 5, { column: 3 }), 6);
    assert.equal(sel("Key_Left", 4, { column: 3 }), 1);
    assert.equal(sel("Key_Left", 1, { column: 3 }), 0);
    assert.equal(sel("Key_Right", 6, { row: true }), 0);
    assert.equal(sel("Key_Left", 0, { row: true }), 6);
    assert.equal(at("Key_Left", 3), null, "a list's search field keeps them for its cursor");
});

test("Ctrl+Tab / Ctrl+Shift+Tab: the second axis, never Tab", () => {
    assert.deepEqual({ ...at("Key_Tab", 2, { modifiers: Qt.ControlModifier }) }, { kind: "section", by: 1 });
    assert.deepEqual({ ...at("Key_Backtab", 2, { modifiers: Qt.ControlModifier | Qt.ShiftModifier }) }, { kind: "section", by: -1 });
    assert.deepEqual({ ...at("Key_Tab", 2, { modifiers: Qt.ControlModifier | Qt.ShiftModifier }) }, { kind: "section", by: -1 });
    assert.equal(at("Key_Tab", 0, { modifiers: Qt.ControlModifier, count: 0 }).kind, "section", "with no entries too");
});

test("other keys and an empty list: nothing", () => {
    assert.equal(at("Key_A", 1), null);
    assert.equal(at("Key_Tab", 0, { count: 0 }), null);
    assert.equal(at("Key_Home", 0, { count: 0 }), null);
});

test("wrap: the round arithmetic the surfaces share", () => {
    assert.equal(wrap(6, 1, 7), 0);
    assert.equal(wrap(0, -1, 7), 6);
    assert.equal(wrap(2, -9, 7), 0);
    assert.equal(wrap(-1, 1, 7), 0);
    assert.equal(wrap(-1, -1, 7), 6);
    assert.equal(wrap(0, 1, 0), -1);
});
