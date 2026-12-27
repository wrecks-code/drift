// Unit tests for parts/date/calendar.js and parts/time/timers.js, the Drift bar's Date and Time popouts. Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import { loadClock, loadDuration } from "./clock-lib.mjs";

const load = (file, names) => {
    const ctx = { Clock: loadClock(), Dur: loadDuration() };
    vm.runInNewContext(readFileSync(new URL(file, import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "").replace(/^\.import .*$/gm, "") + `\nthis.X = { ${names} };`, ctx);
    return ctx.X;
};
const Cal = load("../../parts/date/calendar.js", "weeks, shift, sameDay, daysBetween, away, yearLeft, years");
const T = load("../../parts/time/timers.js", "clock, remaining, nudge, spoken, turn, hhmm, nextAt, stale, parseDuration, parseTime");

test("weeks: six rows from the locale's first weekday, the month's days marked", () => {
    const w = Cal.weeks(2026, 11, 1); // December 2026 starts on a Tuesday
    assert.equal(w.length, 6);
    assert.equal(w[0].days[0].d, 30); // Monday 30 November
    assert.equal(w[0].days[0].inMonth, false);
    assert.equal(w[0].days[1].d, 1);
    assert.equal(w[0].days[1].inMonth, true);
    assert.equal(w[4].days[3].d, 31);
    const sunday = Cal.weeks(2026, 11, 7);
    assert.equal(sunday[0].days[0].d, 29); // Sunday 29 November
    assert.equal(Cal.weeks(2026, 1, 1)[0].days[0].d, 26); // February 2026 starts on a Sunday: Monday 26 January first
});

test("shift: across the year", () => {
    assert.deepEqual({ ...Cal.shift(2026, 11, 1) }, { year: 2027, month: 0 });
    assert.deepEqual({ ...Cal.shift(2026, 0, -1) }, { year: 2025, month: 11 });
    assert.deepEqual({ ...Cal.shift(2026, 5, -18) }, { year: 2024, month: 11 });
    assert.ok(Cal.sameDay(new Date(2026, 11, 7, 1), new Date(2026, 11, 7, 23)));
});

test("timer readout: rounds up while running, hours when needed", () => {
    assert.equal(T.clock(754000, false), "12:34");
    assert.equal(T.clock(3754000, false), "1:02:34");
    assert.equal(T.clock(400, true), "00:01");
    assert.equal(T.clock(-5, true), "00:00");
});

test("timer state: what is left, nudges kept in range, named durations", () => {
    assert.equal(T.remaining({ state: "running", endsAt: 5000 }, 2000), 3000);
    assert.equal(T.remaining({ state: "running", endsAt: 5000 }, 9000), 0);
    assert.equal(T.remaining({ state: "paused", leftMs: 1234 }, 0), 1234);
    assert.equal(T.remaining({ state: "idle", durationMs: 60000 }, 0), 60000);
    assert.equal(T.nudge(60000, -120000), 10000);
    assert.equal(T.nudge(86400000, 60000), 86400000);
    assert.equal(T.spoken(300000), "5 min");
    assert.equal(T.spoken(5400000), "1 h 30 min");
    assert.equal(T.spoken(45000), "45 s");
});

test("distance: whole days across a clock change, in words", () => {
    assert.equal(Cal.daysBetween(new Date(2026, 2, 28, 23), new Date(2026, 2, 30, 1)), 2);
    assert.deepEqual([0, 1, -1, 16, -3].map(Cal.away), ["today", "tomorrow", "yesterday", "in 16 days", "3 days ago"]);
    assert.equal(Cal.yearLeft(new Date(2026, 11, 8)), "23 days left in 2026");
    assert.equal(Cal.yearLeft(new Date(2026, 11, 31)), "last day of 2026");
    assert.equal(Cal.years(2026).join(), "2016,2017,2018,2019,2020,2021,2022,2023,2024,2025,2026,2027");
});

test("alarm time: hour and minute turn on their own, the next such time, how late it still rings", () => {
    assert.equal(T.hhmm(450), "07:30");
    assert.equal(T.hhmm(13 * 60 + 5, { timeFormat: "h:mm AP" }), "1:05 PM");
    assert.equal(T.turn(450, true, -8), 23 * 60 + 30);
    assert.equal(T.turn(7 * 60 + 59, false, 1), 7 * 60);
    assert.equal(T.turn(7 * 60, false, -5), 7 * 60 + 55);
    const now = new Date(2026, 11, 8, 22, 0).getTime();
    assert.equal(T.nextAt(450, now), new Date(2026, 11, 9, 7, 30).getTime());
    assert.equal(T.nextAt(23 * 60, now), new Date(2026, 11, 8, 23, 0).getTime());
    assert.equal(T.nextAt(22 * 60, now), new Date(2026, 11, 9, 22, 0).getTime());
    assert.equal(T.stale(now - 9 * 60000, now), false);
    assert.equal(T.stale(now - 11 * 60000, now), true);
});

test("typed timer: minutes alone, m:ss as it shows, h:mm:ss; nonsense is NaN, the range kept", () => {
    assert.equal(T.parseDuration("25"), 25 * 60000);
    assert.equal(T.parseDuration(" 1:30 "), 90000);
    assert.equal(T.parseDuration("1:02:30"), 3750000);
    assert.equal(T.parseDuration("0:05"), 10000);
    assert.equal(T.parseDuration("2000"), 24 * 3600000);
    for (const bad of ["", "abc", "1:75", "0", "-5", "1.5", "1:2:3:4"])
        assert.ok(Number.isNaN(T.parseDuration(bad)), bad);
});

test("typed alarm: 24 h, AM/PM in the locale's words or a/p, the hour alone; nonsense is NaN", () => {
    const de = { locale: { amText: "AM", pmText: "PM" } };
    assert.equal(T.parseTime("7:15", de), 7 * 60 + 15);
    assert.equal(T.parseTime("19:30", de), 19 * 60 + 30);
    assert.equal(T.parseTime("715", de), 7 * 60 + 15);
    assert.equal(T.parseTime("7", de), 7 * 60);
    assert.equal(T.parseTime("7:15 PM", de), 19 * 60 + 15);
    assert.equal(T.parseTime("12:05am", de), 5);
    assert.equal(T.parseTime("12 pm", de), 12 * 60);
    assert.equal(T.parseTime("7:15 p", null), 19 * 60 + 15);
    assert.equal(T.parseTime("7:15 nachm.", { locale: { amText: "vorm.", pmText: "nachm." } }), 19 * 60 + 15);
    for (const bad of ["", "24:00", "7:60", "13 pm", "x", "7:5"])
        assert.ok(Number.isNaN(T.parseTime(bad, de)), bad);
});
