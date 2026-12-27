// Unit tests for kit/bar/dates.js, the one way Drift writes a date. Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { loadDates, enGB, deDE, enUS } from "./clock-lib.mjs";

const Dates = loadDates();
const fri = new Date(2026, 11, 11, 12);
const en = { locale: enGB }, de = { locale: deDE }, us = { locale: enUS };

test("each style in English, German and US English", () => {
    const want = {
        day: ["11 Dec", "11. Dez.", "Dec 11"],
        dayLong: ["11 December", "11. Dezember", "December 11"],
        dayYear: ["11 December 2026", "11. Dezember 2026", "December 11, 2026"],
        short: ["Fri 11 Dec", "Fr. 11. Dez.", "Fri Dec 11"],
        shortYear: ["Fri 11 Dec 2026", "Fr. 11. Dez. 2026", "Fri Dec 11, 2026"],
        long: ["Friday, 11 December", "Freitag, 11. Dezember", "Friday, December 11"],
        weekday: ["Fri", "Fr.", "Fri"],
        weekdayLong: ["Friday", "Freitag", "Friday"],
        month: ["December 2026", "Dezember 2026", "December 2026"],
        numeric: ["11/12", "11.12.", "12/11"],
        numericYear: ["11/12/2026", "11.12.2026", "12/11/2026"],
        weekdayNumeric: ["Fri 11/12", "Fr. 11.12.", "Fri 12/11"],
        iso: ["2026-12-11", "2026-12-11", "2026-12-11"]
    };
    assert.deepEqual([...Dates.STYLES].sort(), Object.keys(want).sort());
    for (const [style, [e, d, u]] of Object.entries(want)) {
        assert.equal(Dates.text(fri, style, en), e, style);
        assert.equal(Dates.text(fri, style, de), d, style);
        assert.equal(Dates.text(fri, style, us), u, style);
    }
});

test("a Qt pattern is written as Qt writes it, quotes and padding included", () => {
    assert.equal(Dates.text(new Date(2026, 0, 5), "ddd dd.MM.yy 'KW' d M", de), "Mo. 05.01.26 KW 5 1");
    assert.equal(Dates.text(fri, "ddd d. MMM", en), "Fri 11. Dec");
    assert.equal(Dates.text(fri, "''yyyy", en), "'2026");
});

test("dates as ms or ISO text; no locale: the system's; an empty pattern: short", () => {
    assert.equal(Dates.text(fri.getTime(), "day", en), "11 Dec");
    assert.equal(Dates.text("2026-12-11T12:00", "weekday", de), "Fr.");
    assert.equal(Dates.text(fri, "short", {}), "Fri 11 Dec");
    assert.equal(loadDates(deDE).text(fri, "short", null), "Fr. 11. Dez.");
    assert.equal(Dates.text(fri, "", en), "Fri 11 Dec");
    assert.equal(Dates.pattern("long", de), "dddd, d. MMMM");
});
