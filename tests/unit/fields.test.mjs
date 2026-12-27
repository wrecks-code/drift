// Unit tests for kit/qs/fields.js: what a settings text field accepts. Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const Qt = { Key_Up: 3, Key_Down: 4, Key_Left: 5, Key_Right: 6, Key_PageUp: 7, Key_PageDown: 8, Key_A: 11 };
const ctx = { Qt };
vm.runInNewContext(readFileSync(new URL("../../kit/qs/fields.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "") + "\nthis.F = { number, timeOfDay, minutes, hhmm, timeStep, stepTime, contains, regex };", ctx);
const F = ctx.F;

test("a number: in range, its decimals, empty is unset", () => {
    const lat = { min: -90, max: 90, decimals: 6 };
    assert.equal(F.number("52.5201", lat), "");
    assert.equal(F.number("", lat), "");
    assert.equal(F.number("-0.5", lat), "");
    assert.notEqual(F.number("abc", lat), "");
    assert.notEqual(F.number("91", lat), "");
    assert.notEqual(F.number("1.2345678", lat), "");
    assert.notEqual(F.number("12,5", lat), "");
    assert.notEqual(F.number("1.5", { decimals: 0 }), "");
    assert.notEqual(F.number("", { empty: false }), "");
});
test("a time of day: HH:MM, 00:00 to 23:59", () => {
    for (const t of ["06:00", "6:00", "23:59", "00:00"])
        assert.equal(F.timeOfDay(t), "", t);
    for (const t of ["25:00", "24:00", "12:60", "6", "noon", ""])
        assert.notEqual(F.timeOfDay(t), "", t);
    assert.equal(F.minutes("6:05"), 365);
    assert.equal(F.hhmm(365), "06:05");
    assert.equal(F.hhmm(-15), "23:45");
});
test("time keys: 15 minutes, an hour with Page Up and Down, round the day", () => {
    assert.equal(F.timeStep(Qt.Key_Up), 15);
    assert.equal(F.timeStep(Qt.Key_Left), -15);
    assert.equal(F.timeStep(Qt.Key_PageDown), -60);
    assert.equal(F.timeStep(Qt.Key_A), 0);
    assert.equal(F.stepTime("23:50", 15), "00:00");
    assert.equal(F.stepTime("06:00", -60), "05:00");
});
test("text that must hold a placeholder, and a pattern", () => {
    assert.equal(F.contains("https://x.org/?q=%s", ["%s"]), "");
    assert.equal(F.contains("https://x.org/?q=", ["%s"]), "Needs %s");
    assert.equal(F.contains("", ["%s"]), "");
    assert.equal(F.regex("Cancel(l)?ed"), "");
    assert.notEqual(F.regex("Cancel(ed"), "");
});
