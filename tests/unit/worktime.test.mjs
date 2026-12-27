// Unit tests for parts/workTime/worktime.js. Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import { loadClock, loadDuration } from "./clock-lib.mjs";

const source = file => readFileSync(new URL(file, import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "").replace(/^\.import .*$/gm, "");
const load = (file, names, ctx = {}) => {
    vm.runInNewContext(source(file) + `\nthis.X = { ${names} };`, ctx);
    return ctx.X;
};
const Dur = loadDuration();
const W = load("../../parts/workTime/worktime.js", "path, view, day, tone, pillMs, pillSign, problem, BREAK_SOON_MIN", { Dur, Clock: loadClock() });

test("work time: left, overtime, counting on while checked in, a break, hidden without today's file", () => {
    const now = 1_000_000;
    const day = { day: "2026-12-08", hours: 6.5, checked_in: false, at: now - 600 };
    let v = W.view(day, 0, now, 8, "2026-12-08");
    assert.deepEqual([v.shown, v.state, v.icon, v.overtime, v.ms], [true, "out", "schedule", false, 5400000]);
    v = W.view({ ...day, checked_in: true }, 0, now, 8, "2026-12-08");
    assert.deepEqual([v.state, v.icon, v.ms], ["running", "timer", 4800000]);
    v = W.view({ ...day, hours: 8.2, checked_in: true }, 0, now, 8, "2026-12-08");
    assert.deepEqual([v.state, v.icon, v.overtime], ["over", "more_time", true]);
    v = W.view(day, now + 900, now, 8, "2026-12-08");
    assert.deepEqual([v.shown, v.state, v.icon, v.ms], [true, "break", "coffee", 900000]);
    assert.equal(W.view(day, 0, now, 8, "2026-12-09").shown, false);
    assert.equal(W.view(null, 0, now, 8, "2026-12-08").shown, false);
    assert.equal(W.path("~/.local/state/x.json", "/home/u"), "/home/u/.local/state/x.json");
    assert.equal(W.path("", "/home/u"), "");
});

test("work time: the pill's show option, the settings hint", () => {
    const now = 1_000_000;
    const day = { day: "2026-12-08", hours: 6.5, checked_in: true, at: now - 600 };
    const v = W.view(day, 0, now, 8, "2026-12-08");
    assert.deepEqual([v.hasWork, v.checkedIn, v.workedMs, v.targetMs, v.sinceSec], [true, true, 24_000_000, 28_800_000, 0]);
    assert.equal(W.pillMs(v, "left"), 4_800_000);
    assert.equal(W.pillMs(v, "worked"), 24_000_000);
    const over = W.view({ ...day, hours: 8.5 }, 0, now, 8, "2026-12-08");
    assert.deepEqual([W.pillSign(over, "left"), W.pillSign(over, "worked")], ["+", ""]);
    const brk = W.view(day, now + 900, now, 8, "2026-12-08");
    assert.deepEqual([W.pillMs(brk, "worked"), W.pillSign(brk, "left"), brk.breakMs], [900_000, "", 900_000]);

    const f = "~/w.json";
    assert.match(W.problem("", null, "2026-12-08"), /No work file/);
    assert.match(W.problem(f, null, "2026-12-08"), /does not exist/);
    assert.match(W.problem(f, "{", "2026-12-08"), /not valid JSON/);
    assert.match(W.problem(f, '{"day":"2026-12-07"}', "2026-12-08"), /not from today \(it says 2026-12-07\)/);
    assert.equal(W.problem(f, '{"day":"2026-12-08"}', "2026-12-08"), "");
});

// The popout and the pill on a fixed clock: 2026-12-09 13:25 local time, target 8 h.
const T = (h, m) => new Date(2026, 11, 9, h, m).getTime() / 1000;
const NOW = T(13, 25);
const file = (hours, extra = {}) => ({ day: "2026-12-09", hours, at: NOW, checked_in: true, ...extra });
// -> [pill icon, pill tone, headline "text | note", "label: value" per row (tone after a ! when attention)]
const show = (work, pauseUntil = 0, breakSeen = false) => {
    const v = W.view(work, pauseUntil, NOW, 8, "2026-12-09", breakSeen);
    const d = W.day(v, NOW);
    return [v.icon, W.tone(v), d.headline.text + " | " + d.headline.note + (d.headline.tone === "attention" ? " !" : ""),
            ...d.rows.map(r => r.label + ": " + r.value + (r.tone === "attention" ? " !" : ""))];
};

test("work time popout: before the break, with today's file (no optional fields)", () => {
    // Assumes no break yet and one stretch: due when 6 h are worked.
    assert.deepEqual(show(file(3)), ["timer", "normal", "5 h left | done at 18:25", "Break: by 16:25 · in 3 h", "Worked today: 3 h"]);
});

test("work time popout: the time format of Region & Location", () => {
    const d = W.day(W.view(file(3), 0, NOW, 8, "2026-12-09", false), NOW, { timeFormat: "h:mm AP" });
    assert.deepEqual([d.headline.note, d.rows[0].value], ["done at 6:25 PM", "by 4:25 PM · in 3 h"]);
});

test("work time popout: the break due soon warns in the pill and the row, overdue too", () => {
    assert.equal(W.BREAK_SOON_MIN, 30);
    assert.deepEqual(show(file(5.75)), ["coffee", "attention", "2 h 15 min left | done at 15:40", "Break: by 13:40 · in 15 min !", "Worked today: 5 h 45 min"]);
    // 31 min before: not yet.
    assert.deepEqual(show(file(5.75 - 16 / 60)).slice(0, 2), ["timer", "normal"]);
    // With the fields: none taken, the stretch began 6 h 5 min ago.
    assert.deepEqual(show(file(6, { break_minutes: 0, last_in: T(7, 20), since: T(7, 20) })),
        ["coffee", "attention", "2 h left | done at 15:25", "Break: overdue since 13:20 !", "Worked today: 6 h since 07:20"]);
});

test("work time popout: in the break", () => {
    assert.deepEqual(show(file(4, { checked_in: false }), T(13, 45)),
        ["coffee", "normal", "4 h left | done at 17:45", "Break: until 13:45 · 20 min left", "Worked today: 4 h"]);
    // No work file: the break alone.
    assert.deepEqual(show(null, T(13, 45)), ["coffee", "normal", "Break until 13:45 | 20 min left"]);
});

test("work time popout: after the break", () => {
    const after = { since: T(8, 0), break_minutes: 31, last_in: T(12, 56) };
    assert.deepEqual(show(file(4.5, after)), ["timer", "normal", "3 h 30 min left | done at 16:55", "Break: 31 min taken", "Worked today: 4 h 30 min since 08:00"]);
    // A break taken early: the 6 h stretch from last_in comes first.
    assert.deepEqual(show(file(5, { since: T(7, 0), break_minutes: 30, last_in: T(8, 0) })).slice(3),
        ["Break: by 14:00 · in 35 min", "Worked today: 5 h since 07:00"]);
    // Without the fields: no break row from 6 h on, nor after a break the widget saw.
    assert.deepEqual(show(file(6.5)), ["timer", "normal", "1 h 30 min left | done at 14:55", "Worked today: 6 h 30 min"]);
    assert.deepEqual(show(file(4), 0, true), ["timer", "normal", "4 h left | done at 17:25", "Worked today: 4 h"]);
});

test("work time popout: overtime", () => {
    // 31 min taken: 45 min are due before 9 h, so the rest of the break shows again.
    assert.deepEqual(show(file(8.25, { since: T(8, 0), break_minutes: 31, last_in: T(12, 30) })),
        ["more_time", "attention", "15 min overtime | since 13:10 !", "Break: by 14:10 · in 45 min", "Worked today: 8 h 15 min since 08:00"]);
    assert.deepEqual(show(file(8.25, { break_minutes: 45 })), ["more_time", "attention", "15 min overtime | since 13:10 !", "Break: 45 min taken", "Worked today: 8 h 15 min"]);
    // Checked out after it: quiet, no note.
    assert.deepEqual(show(file(8.5, { checked_in: false })), ["more_time", "quiet", "30 min overtime | ", "Worked today: 8 h 30 min", "Status: Checked out"]);
});

test("work time popout: not checked in, checked out", () => {
    assert.deepEqual(show(file(0, { checked_in: false })), ["schedule", "quiet", "8 h left | ", "Status: Not checked in"]);
    assert.deepEqual(show(file(7.5, { checked_in: false, break_minutes: 30 })), ["schedule", "quiet", "30 min left | ", "Break: 30 min taken", "Worked today: 7 h 30 min", "Status: Checked out"]);
    assert.deepEqual(show(null), ["schedule", "quiet", "Not checked in today | "]);
});

test("work time popout: old data", () => {
    // The writer stopped 25 min ago: the time counts on from `at`, the status says since when.
    assert.deepEqual(show(file(3, { at: T(13, 0) })), ["timer", "normal", "4 h 35 min left | done at 18:00", "Break: by 16:00 · in 2 h 35 min", "Worked today: 3 h 25 min", "Status: Not updated since 13:00"]);
    // 10 min is still fresh.
    assert.equal(show(file(3, { at: T(13, 15) })).length, 5);
});

test("work time popout: junk in the optional fields counts as absent, never a Target row", () => {
    assert.deepEqual(show(file(3, { since: "x", break_minutes: -5, last_in: null })), show(file(3)));
    assert.deepEqual(show(file(3, { break_minutes: null })), show(file(3)));
    for (const w of [file(3), file(8.25), file(0, { checked_in: false })])
        assert.ok(!show(w).some(r => /Target|none right now/.test(r)));
});
