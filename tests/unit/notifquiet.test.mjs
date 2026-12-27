// Unit tests for surfaces/notifications/quiet.js: quiet hours, daily or on weekdays, past midnight.
// Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const ctx = {};
vm.runInNewContext(readFileSync(new URL("../../surfaces/notifications/quiet.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "") +
    "\nthis.X = { span, minutesOf };", ctx);
const Q = ctx.X;
// Wednesday 2026-12-16 and Saturday 2026-12-19, local time.
const at = (day, h, m) => new Date(2026, 11, day, h, m).getTime();

test("quiet: off, or no valid times, is never quiet", () => {
    assert.equal(Q.span(at(16, 23, 0), "off", "22:00", "07:00"), null);
    assert.equal(Q.span(at(16, 23, 0), "daily", "", "07:00"), null);
    assert.equal(Q.span(at(16, 23, 0), "daily", "22:00", "22:00"), null);
});

test("quiet: a span past midnight, before and after it", () => {
    assert.deepEqual({ ...Q.span(at(16, 23, 0), "daily", "22:00", "07:00") }, { start: at(16, 22, 0), end: at(17, 7, 0) });
    assert.deepEqual({ ...Q.span(at(17, 6, 59), "daily", "22:00", "07:00") }, { start: at(16, 22, 0), end: at(17, 7, 0) });
    assert.equal(Q.span(at(17, 7, 0), "daily", "22:00", "07:00"), null);
    assert.equal(Q.span(at(16, 21, 59), "daily", "22:00", "07:00"), null);
});

test("quiet: within a day", () => {
    assert.ok(Q.span(at(16, 12, 30), "daily", "12:00", "13:00"));
    assert.equal(Q.span(at(16, 13, 0), "daily", "12:00", "13:00"), null);
});

test("quiet: weekdays count by the day the span starts", () => {
    assert.equal(Q.span(at(19, 23, 0), "weekdays", "22:00", "07:00"), null);
    // Friday night runs into Saturday morning.
    assert.ok(Q.span(at(19, 6, 0), "weekdays", "22:00", "07:00"));
    assert.ok(Q.span(at(16, 23, 0), "weekdays", "22:00", "07:00"));
});
