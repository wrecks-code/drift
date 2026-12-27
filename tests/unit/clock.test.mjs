// Unit tests for kit/bar/clock.js, the one time format of Drift. Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const ctx = {};
vm.runInNewContext(readFileSync(new URL("../../kit/bar/clock.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "") + "\nthis.C = { CHOICES, format, time, range };", ctx);
const C = ctx.C;
const look = f => ({ timeFormat: f });
const at = (h, m, s) => new Date(2026, 11, 11, h, m, s || 0);

test("time: every choice, morning, afternoon, midnight and noon", () => {
    const cases = {
        "HH:mm": ["07:05", "14:05", "00:00", "12:00"],
        "H:mm": ["7:05", "14:05", "0:00", "12:00"],
        "h:mm AP": ["7:05 AM", "2:05 PM", "12:00 AM", "12:00 PM"],
        "h:mm": ["7:05", "2:05", "12:00", "12:00"]
    };
    for (const [f, want] of Object.entries(cases))
        assert.deepEqual([at(7, 5), at(14, 5), at(0, 0), at(12, 0)].map(d => C.time(d, look(f))), want, f);
});

test("time: an unknown or missing format is 24 h (the old \"host\", a look without it)", () => {
    for (const l of [look("host"), look(""), {}, null, undefined])
        assert.equal(C.time(at(9, 30), l), "09:30");
    assert.equal(C.format(look("h:mm")), "h:mm");
    assert.equal(C.format(look("hh:mm")), "HH:mm");
});

test("time: seconds only on request, before AM/PM", () => {
    assert.equal(C.time(at(14, 5, 9), look("HH:mm"), true), "14:05:09");
    assert.equal(C.time(at(14, 5, 9), look("h:mm AP"), true), "2:05:09 PM");
    assert.equal(C.time(at(14, 5, 9), look("h:mm AP")), "2:05 PM");
});

test("time: takes a Date, ms or an ISO text; AM/PM in the locale's words, upper case", () => {
    const d = at(14, 5);
    assert.equal(C.time(d.getTime(), look("HH:mm")), "14:05");
    assert.equal(C.time("2026-12-11T14:05", look("HH:mm")), "14:05");
    assert.equal(C.time(d, { timeFormat: "h:mm AP", locale: { amText: "vorm.", pmText: "nachm." } }), "2:05 NACHM.");
    assert.equal(C.time(d, { timeFormat: "h:mm AP", locale: { amText: "", pmText: "" } }), "2:05 PM");
});

test("range: one AM/PM when both halves match, the end alone without a start", () => {
    assert.equal(C.range(at(9, 0), at(10, 30), look("HH:mm")), "09:00–10:30");
    assert.equal(C.range(at(9, 0), at(10, 30), look("h:mm AP")), "9:00–10:30 AM");
    assert.equal(C.range(at(11, 30), at(13, 0), look("h:mm AP")), "11:30 AM–1:00 PM");
    assert.equal(C.range(at(11, 30), at(13, 0), look("h:mm")), "11:30–1:00");
    assert.equal(C.range(at(9, 0), null, look("h:mm AP")), "9:00 AM");
    assert.equal(C.range(at(9, 0), "", look("HH:mm")), "09:00");
});

test("CHOICES: the four values the setting stores, 24 h first (the default)", () => {
    assert.deepEqual([...C.CHOICES.map(c => c.value)], ["HH:mm", "H:mm", "h:mm AP", "h:mm"]);
});
