// Unit tests for kit/services/calendar-events.js and kit/bar/duration.js, the calendar feed and durations the calendar and work widgets
// share (Next Meeting, All-Day Events, Work Time). Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import { loadDuration } from "./clock-lib.mjs";

const source = file => readFileSync(new URL(file, import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "").replace(/^\.import .*$/gm, "");
const load = (file, names, ctx = {}) => {
    vm.runInNewContext(source(file) + `\nthis.X = { ${names} };`, ctx);
    return ctx.X;
};
const E = load("../../kit/services/calendar-events.js", "parse, date, startMs, endMs, cancelled");
const Dur = loadDuration();

test("events: a broken feed, cancelled by status or title prefix, durations", () => {
    assert.equal(E.parse("nope").length, 0);
    assert.equal(E.parse('{"events":[{"summary":"x"}]}').length, 1);
    assert.equal(E.cancelled({ status: "cancelled", summary: "x" }, []), true);
    assert.equal(E.cancelled({ summary: "Canceled: Weekly" }, ["Canceled"]), true);
    assert.equal(E.cancelled({ summary: "canceled: weekly" }, ["Canceled"]), true);
    assert.equal(E.cancelled({ summary: "Weekly (Canceled)" }, ["Canceled"]), false);
    assert.equal(Dur.duration(91 * 60000), "1h31m");
    assert.equal(Dur.duration(45 * 60000), "45m");
    assert.equal(Dur.duration(120 * 60000), "2h");
    assert.equal(Dur.duration(30000), "<1m");
});
test("events: an all-day event is its calendar day at local midnight", () => {
    const d = E.date("2026-12-08T00:00:00Z", true);
    assert.equal(d.getDate(), 8);
    assert.equal(d.getHours(), 0);
});
