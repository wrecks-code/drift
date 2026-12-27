// Unit tests for parts/date/date.js, the ISO week drift · Date shows. Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import { loadDates, deDE, enUS } from "./clock-lib.mjs";

const ctx = {};
vm.runInNewContext(readFileSync(new URL("../../parts/date/date.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "") + "\nthis.W = { isoWeek, format, week };", ctx);
const { isoWeek } = ctx.W;
const day = (y, m, d) => new Date(y, m - 1, d, 12);

test("isoWeek: weeks start Monday, week 1 holds the first Thursday", () => {
    assert.equal(isoWeek(day(2026, 12, 6)), 49);
    assert.equal(isoWeek(day(2026, 12, 7)), 50);
    assert.equal(isoWeek(day(2026, 1, 1)), 1);
});

test("isoWeek: the year's edges belong to the neighbouring year's weeks", () => {
    assert.equal(isoWeek(day(2021, 1, 3)), 53);   // Sunday, still 2020's week 53
    assert.equal(isoWeek(day(2024, 12, 30)), 1);  // Monday, already 2025's week 1
    assert.equal(isoWeek(day(2026, 12, 31)), 53);
});

test("format: a style or a stored pattern as it is, custom with its fallback; the week as the pill shows it", () => {
    const { format, week } = ctx.W;
    assert.equal(format("dd.MM.yyyy", "x"), "dd.MM.yyyy");
    assert.equal(format("custom", "d MMMM"), "d MMMM");
    assert.equal(format("custom", ""), "short");
    assert.equal(format("short", "x"), "short");
    assert.equal(format("", ""), "short");
    assert.equal(week(day(2026, 12, 7)), "W50");
});

test("the default date follows the language of dates, not one owner's German", () => {
    const d = {};
    vm.runInNewContext(readFileSync(new URL("../../parts/date/defaults.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "") + "\nthis.D = defaults;", d);
    const fmt = ctx.W.format(d.D.format, d.D.customFormat);
    assert.equal(loadDates(enUS).text(day(2026, 12, 11), fmt, null), "Fri Dec 11");
    assert.equal(loadDates(deDE).text(day(2026, 12, 11), fmt, null), "Fr. 11. Dez.");
});
