// Unit tests for kit/bar/duration.js: the one way Drift writes a span of time.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const ctx = {};
vm.runInNewContext(readFileSync(new URL("../../kit/bar/duration.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "") + "\nthis.D = { short, duration, spoken, ago, until, days };", ctx);
const D = ctx.D;
const min = 60000, h = 60 * min, day = 24 * h;

test("short: the pill's form", () => {
    assert.equal(D.short(91 * min), "1h31m");
    assert.equal(D.short(45 * min), "45m");
    assert.equal(D.short(30000), "<1m");
    assert.equal(D.short(2 * h), "2h");
    assert.equal(D.duration, D.short);
});

test("spoken: every unit, or the largest `most`", () => {
    assert.equal(D.spoken(5 * min), "5 min");
    assert.equal(D.spoken(90 * min), "1 h 30 min");
    assert.equal(D.spoken(45000), "45 s");
    assert.equal(D.spoken(h + 30 * min + 5000), "1 h 30 min 5 s");
    assert.equal(D.spoken(0), "0 s");
    assert.equal(D.spoken(1500), "1.5 s");
    assert.equal(D.spoken(2 * day + 3 * h + 5 * min, 2), "2 days 3 h");
    assert.equal(D.spoken(day + 5 * min, 2), "1 day", "a gap counts: no '1 day 5 min'");
    assert.equal(D.spoken(3 * h + 5 * min + 9000, 2, "min"), "3 h 5 min");
    assert.equal(D.spoken(30000, 2, "min"), "under 1 min");
});

test("ago, until, days", () => {
    assert.equal(D.ago(30000), "just now");
    assert.equal(D.ago(5 * min), "5 min ago");
    assert.equal(D.ago(3 * h + 20 * min), "3 h ago");
    assert.equal(D.ago(day), "1 day ago");
    assert.equal(D.ago(3 * day), "3 days ago");
    assert.equal(D.until(90 * min), "in 1 h 30 min");
    assert.equal(D.until(20000), "in under 1 min");
    assert.equal(D.days(1), "1 day");
    assert.equal(D.days(3), "3 days");
});
