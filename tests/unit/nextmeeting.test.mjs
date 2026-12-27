// Unit tests for parts/nextMeeting/meetings.js. Run: node --test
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
const M = load("../../parts/nextMeeting/meetings.js", "next, withNext, countdown, showTitle, link, eventLink, phase, left, agenda, due, remindKey, reminder", { E, Dur });

const at = (h, m = 0, day = 8) => new Date(2026, 11, day, h, m).getTime();
const iso = ms => new Date(ms).toISOString();
const meeting = (summary, h, m, minutes, extra = {}) => ({ summary, start: iso(at(h, m, extra.day ?? 8)), end: iso(at(h, m, extra.day ?? 8) + minutes * 60000), ...extra });

test("next meeting: the next one today, all-day ones never, nothing from tomorrow", () => {
    const evs = [meeting("Later", 15, 0, 30), meeting("Soon", 11, 0, 30), meeting("Lunch", 10, 30, 30, { allDay: true }),
                 meeting("Tomorrow", 9, 0, 30, { day: 9 })];
    assert.equal(M.next(evs, at(10, 0), 0).summary, "Soon");
    assert.equal(M.next(evs, at(16, 0), 0), null);
    assert.equal(M.countdown(M.next(evs, at(10, 0), 0), at(10, 0)), "1h");
});
test("next meeting: one just after midnight counts down before it, from an hour ahead", () => {
    const evs = [meeting("Late call", 0, 10, 30, { day: 9 }), meeting("Tomorrow", 9, 0, 30, { day: 9 })];
    assert.equal(M.next(evs, at(23, 55), 0).summary, "Late call");
    assert.equal(M.countdown(M.next(evs, at(23, 55), 0), at(23, 55)), "15m");
    assert.equal(M.next(evs, at(23, 0), 0), null, "more than an hour ahead: not yet");
    assert.equal(M.next(evs, at(0, 5, 9), 0).summary, "Late call", "after midnight it is today's");
    assert.equal(M.next(evs, at(16, 0), 0), null, "tomorrow morning stays tomorrow's");
    const today = [meeting("A", 9, 0, 30)];
    assert.deepEqual(M.withNext(today, evs[0]).map(e => e.summary), ["A", "Late call"]);
    assert.equal(M.withNext(today, today[0]), today);
    assert.equal(M.withNext(today, null), today);
    const rows = M.agenda(M.withNext([], evs[0]), at(23, 55));
    assert.deepEqual([...rows].map(r => r.kind === "day" ? r.when : r.ev.summary), ["tomorrow", "Late call"]);
});
test("next meeting: a running one stays for the now window, then the next one", () => {
    const evs = [meeting("Daily", 9, 0, 15), meeting("Review", 10, 0, 60)];
    assert.equal(M.next(evs, at(9, 3), 5 * 60000).summary, "Daily");
    assert.equal(M.countdown(evs[0], at(9, 3)), "Now");
    assert.equal(M.next(evs, at(9, 6), 5 * 60000).summary, "Review");
    assert.equal(M.next(evs, at(9, 3), 0).summary, "Review");
});
test("next meeting: links, phases, the agenda by day", () => {
    assert.equal(M.link({ meetingUrl: " https://teams.example/join?x=1 " }), "https://teams.example/join?x=1");
    assert.equal(M.link({ meetingUrl: "javascript:alert(1)" }), "");
    assert.equal(M.link(null), "");
    const ev = meeting("Daily", 9, 0, 15);
    assert.equal(M.phase(ev, at(8, 0)), "upcoming");
    assert.equal(M.phase(ev, at(9, 5)), "now");
    assert.equal(M.phase(ev, at(10, 0)), "past");
    // How much of a running meeting is left: its water in the popout.
    assert.equal(M.left(ev, at(8, 0)), 0);
    assert.ok(Math.abs(M.left(ev, at(9, 5)) - 10 / 15) < 1e-9);
    assert.equal(M.left(ev, at(10, 0)), 0);
    const rows = M.agenda([meeting("B", 14, 0, 30), meeting("C", 9, 0, 30, { day: 9 }), meeting("A", 9, 0, 30)], at(8, 0));
    assert.deepEqual([...rows].map(r => r.kind === "day" ? r.when || "day" : r.ev.summary), ["today", "A", "B", "tomorrow", "C"]);
});
const allDay = summary => ({ summary, allDay: true, start: "2026-12-08T00:00:00Z", end: "2026-12-09T00:00:00Z" });
test("next meeting: an all-day event is one quiet row under the day's heading, never a card", () => {
    const rows = M.agenda([meeting("Daily", 9, 0, 15), allDay("Holiday: Anna"), allDay("Birthday")], at(9, 5));
    assert.deepEqual(JSON.parse(JSON.stringify(rows.map(r => r.kind))), ["day", "allDay", "event"]);
    assert.deepEqual(JSON.parse(JSON.stringify(rows[1].titles)), ["Holiday: Anna", "Birthday"]);
    assert.equal(rows[2].ev.summary, "Daily");
    assert.equal(M.phase(rows[2].ev, at(9, 5)), "now");
    const only = M.agenda([allDay("Holiday")], at(9, 5));
    assert.deepEqual(JSON.parse(JSON.stringify(only.map(r => r.kind))), ["day", "allDay"]);
});
test("next meeting: defaults — today's agenda, no showTitle, the title width stays", () => {
    const D = load("../../parts/nextMeeting/defaults.js", "defaults");
    assert.equal(D.defaults.agendaDays, 1);
    assert.equal(D.defaults.titleWidth, 320);
    assert.equal("showTitle" in D.defaults, false);
    assert.equal(D.defaults.display, "hover");
    assert.equal(D.defaults.titleLeadMinutes, 15);
    assert.equal("dayLink" in D.defaults, false); // drift · Calendar's now
    assert.equal("refreshSeconds" in D.defaults, false);
});
test("next meeting: the title by display mode, far, near and running", () => {
    const ev = meeting("Review", 10, 0, 60), now5 = 5 * 60000;
    const far = at(9, 0), near = at(9, 50), edge = at(9, 45), running = at(10, 3);
    const show = (display, hovered, t, lead = 15) => M.showTitle(display, hovered, M.next([ev], t, now5), t, lead);
    for (const t of [far, near, running]) {
        assert.equal(show("full", true, t), true);
        assert.equal(show("compact", false, t), false);
        assert.equal(show("compact", true, t), false);
    }
    assert.equal(show("hover", false, far), false);
    assert.equal(show("hover", true, far), true);
    assert.equal(show("hover", false, edge), true);
    assert.equal(show("hover", false, near), true);
    assert.equal(show("hover", false, running), true);
    assert.equal(show("hover", false, at(10, 6)), false);
    assert.equal(show("hover", false, near, 5), false);
    assert.equal(show("hover", false, at(9, 56), 5), true);
    assert.equal(show("hover", false, near, 0), false);
    assert.equal(show("hover", true, near, 0), true);
    assert.equal(M.showTitle("hover", false, null, near, 15), false);
});
test("next meeting: an open agenda folds the title, near or running; full and compact stay", () => {
    const ev = meeting("Review", 10, 0, 60), now5 = 5 * 60000;
    const show = (display, hovered, t, popoutOpen) => M.showTitle(display, hovered, M.next([ev], t, now5), t, 15, popoutOpen);
    for (const t of [at(9, 0), at(9, 50), at(10, 3)]) {
        assert.equal(show("hover", false, t, true), false);
        assert.equal(show("hover", true, t, true), false);
        assert.equal(show("full", false, t, true), true);
        assert.equal(show("compact", false, t, true), false);
    }
    assert.equal(show("hover", false, at(9, 50), false), true);
});
test("next meeting: a row opens the event's own link, else the day link, else nothing", () => {
    const day = "https://cal.example/day/{date}";
    const own = { ...meeting("A", 9, 5, 30), url: "https://cal.example/event/1" };
    const plain = meeting("B", 9, 5, 30);
    assert.equal(M.eventLink(own, day), "https://cal.example/event/1");
    assert.equal(M.eventLink(own, ""), "https://cal.example/event/1");
    assert.equal(M.eventLink(plain, day), "https://cal.example/day/2026-12-08");
    assert.equal(M.eventLink({ ...plain, url: "" }, day), "https://cal.example/day/2026-12-08");
    assert.equal(M.eventLink(plain, ""), "");
    assert.equal(M.eventLink(plain, "https://cal.example/day"), "");
    assert.equal(M.eventLink(plain, "javascript:{date}"), "");
    assert.equal(M.eventLink({ ...plain, url: "file:///etc/passwd" }, ""), "");
    assert.equal(M.eventLink({ ...meeting("C", 0, 0, 60), allDay: true, start: "2026-12-09T00:00:00Z" }, day), "https://cal.example/day/2026-12-09");
    assert.equal(M.eventLink(null, day), "");
});

test("reminders: a meeting starting within the minutes, all-day ones never, off at 0", () => {
    const evs = [meeting("Sync", 10, 5, 30, { uid: "a/1", meetingUrl: "https://teams.microsoft.com/l/x" }), meeting("Later", 10, 30, 30),
                 meeting("Gone", 9, 50, 30), meeting("Day", 10, 2, 30, { allDay: true })];
    assert.deepEqual([...M.due(evs, at(10, 0), 5).map(e => e.summary)], ["Sync"]);
    assert.deepEqual([...M.due(evs, at(10, 0), 0).map(e => e.summary)], []);
    assert.deepEqual([...M.due(evs, at(10, 0), 1).map(e => e.summary)], []);
    const r = M.reminder(evs[0], at(10, 0));
    assert.equal(r.body, "Starts in 5 minutes");
    assert.equal(r.join, "https://teams.microsoft.com/l/x");
    assert.match(M.remindKey(evs[0]), /^a_1@[\w.:-]+$/);
    assert.equal(M.remindKey(evs[0]), M.remindKey({ ...evs[0] }), "the same meeting, the same key");
});
