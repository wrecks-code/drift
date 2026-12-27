// Unit tests for kit/services/calendar.js (drift · Calendar's rules on the feed) and the move of
// the shared keys out of Next Meeting and All-Day Events. Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const source = file => readFileSync(new URL(file, import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "").replace(/^\.import .*$/gm, "");
const load = (file, names, ctx = {}) => {
    vm.runInNewContext(source(file) + `\nthis.X = { ${names} };`, ctx);
    return ctx.X;
};
const plain = v => JSON.parse(JSON.stringify(v));
const E = load("../../kit/services/calendar-events.js", "parse, date, startMs, endMs, cancelled");
const S = load("../../kit/qs/settings.js", "read, list");
const C = load("../../kit/services/calendar.js", "rules, clean", { E, DS: S });
const CalD = load("../../parts/calendar/defaults.js", "defaults").defaults;
const MeetD = load("../../parts/nextMeeting/defaults.js", "defaults").defaults;
const DayD = load("../../parts/allDayEvents/defaults.js", "defaults").defaults;
const M = load("../../parts/nextMeeting/meetings.js", "next, agenda", { E });
const A = load("../../parts/allDayEvents/allday.js", "titles, entries", { E });
const STORES = JSON.parse(readFileSync(new URL("fixtures/calendar-migration.json", import.meta.url), "utf8"));

const at = (h, m = 0) => new Date(2026, 11, 8, h, m).getTime();
const iso = ms => new Date(ms).toISOString();
const timed = (summary, h, m, minutes, extra = {}) => ({ summary, allDay: false, start: iso(at(h, m)), end: iso(at(h, m) + minutes * 60000), ...extra });
const allDay = (summary, extra = {}) => ({ summary, allDay: true, start: "2026-12-08T00:00:00Z", end: "2026-12-09T00:00:00Z", ...extra });

test("rules: cancelled ones and hidden titles out, the pattern removed, the input untouched", () => {
    const evs = [timed("Canceled: Weekly", 9, 0, 30), timed("Daily", 9, 30, 15), timed("Out of office", 10, 0, 60),
                 timed("Review (Monday)", 11, 0, 30), timed("Gone", 12, 0, 30, { status: "cancelled" }), allDay("Out of office (Monday)")];
    const r = C.rules(S.read({ hideTitles: "Out of office", stripPattern: " *\\((Monday|Tuesday)\\)$" }, CalD));
    assert.deepEqual(plain(C.clean(evs, r).map(ev => ev.summary)), ["Daily", "Review"]);
    assert.equal(evs[3].summary, "Review (Monday)");
    const none = C.rules(S.read({}, CalD));
    assert.deepEqual(plain(C.clean(evs, none).map(ev => ev.summary)), ["Daily", "Out of office", "Review (Monday)", "Out of office (Monday)"]);
    const broken = C.rules(S.read({ stripPattern: "(unclosed" }, CalD));
    assert.equal(broken.strip, null);
    assert.equal(C.clean(evs, broken).length, 4);
});

test("a title with a comma can be hidden: the list is an array", () => {
    const evs = [timed("Lunch, team", 12, 0, 60), timed("Lunch", 12, 30, 30), timed("team", 13, 0, 30)];
    const r = C.rules(S.read({ hideTitles: ["Lunch, team"] }, CalD));
    assert.deepEqual(plain(C.clean(evs, r).map(ev => ev.summary)), ["Lunch", "team"]);
    const before = C.rules(S.read({ hideTitles: "Lunch, team" }, CalD));
    assert.deepEqual(plain(C.clean(evs, before).map(ev => ev.summary)), ["Lunch, team"], "comma older text: two titles");
});

// What the two widgets showed by an older version, each with its own copy of the keys (the logic of
// meetings.js and allday.js as they were): the reference for an older store. One change is
// meant: the agenda's all-day row now loses what "Remove from titles" removes, as the All-Day
// Events pill always did (`stripAgenda` applies it to the reference).
function before(store, events, now, today, stripAgenda = false) {
    const meet = S.read(store.driftNextMeeting, { ...MeetD, hideTitles: "", cancelledPrefixes: "Canceled, Cancelled" });
    const day = S.read(store.driftAllDayEvents, { ...DayD, cancelledPrefixes: "Canceled, Cancelled", stripPattern: "" });
    const hidden = S.list(meet.hideTitles), prefixes = S.list(meet.cancelledPrefixes);
    const kept = events.filter(ev => !(E.cancelled(ev, prefixes) || hidden.indexOf(ev.summary ?? "") >= 0));
    const re = day.stripPattern ? new RegExp(day.stripPattern) : null;
    const allDayKept = events.filter(ev => !E.cancelled(ev, S.list(day.cancelledPrefixes))).map(ev => ({ ...ev, summary: re ? String(ev.summary).replace(re, "").trim() : ev.summary }));
    const strip = t => stripAgenda && re ? t.replace(re, "").trim() : t;
    return { next: M.next(kept, now, meet.nowWindowMinutes * 60000)?.summary ?? null,
             agenda: M.agenda(kept, now).map(r => r.kind === "event" ? r.ev.summary : r.kind === "allDay" ? r.titles.map(strip).join("|") : r.kind),
             allDay: A.titles(allDayKept, today) };
}

function after(store, events, now, today) {
    const meet = S.read(store.driftNextMeeting, MeetD);
    const shown = C.clean(events, C.rules(S.read(store.driftCalendar, CalD)));
    return { next: M.next(shown, now, meet.nowWindowMinutes * 60000)?.summary ?? null,
             agenda: M.agenda(shown, now).map(r => r.kind === "event" ? r.ev.summary : r.kind === "allDay" ? r.titles.join("|") : r.kind),
             allDay: A.titles(shown, today) };
}

test("an older store: the same meetings, agenda and all-day events after the migration", () => {
    const feed = [
        timed("Abwesend", 8, 0, 240),
        timed("Abgesagt: Jour fixe", 9, 0, 30),
        timed("Canceled: Weekly", 9, 30, 30),
        timed("Daily", 10, 0, 15),
        timed("Abwesend", 11, 0, 60),
        timed("Dentist", 13, 0, 60),
        timed("Gone", 14, 0, 30, { status: "cancelled" }),
        allDay("Offsite: Anna (Dienstag)"),
        allDay("Reunion (Dienstag)"),
        allDay("Abgesagt: Teamtag (Dienstag)"),
        allDay("Cancelled: Offsite")
    ];
    for (const [h, m] of [[7, 0], [9, 5], [10, 2], [10, 30], [12, 30], [15, 0]]) {
        const old = plain(before(STORES.before, feed, at(h, m), "2026-12-08", true));
        assert.deepEqual(plain(after(STORES.after, feed, at(h, m), "2026-12-08")), old, `at ${h}:${m}`);
    }
    // The fixture says something: hidden, cancelled and stripped events are really there.
    const shown = after(STORES.after, feed, at(9, 5), "2026-12-08");
    assert.equal(shown.next, "Daily");
    assert.deepEqual(plain(shown.allDay), ["Offsite: Anna", "Reunion"]);
    assert.ok(!shown.agenda.includes("Abwesend"));
    // The one change: the agenda's all-day row without the weekday, like the pill.
    assert.ok(shown.agenda.includes("Offsite: Anna|Reunion"));
    assert.ok(plain(before(STORES.before, feed, at(9, 5), "2026-12-08")).agenda.includes("Offsite: Anna (Dienstag)|Reunion (Dienstag)"));
});

test("the widgets' defaults: the same as before for an untouched store", () => {
    const feed = [timed("Canceled: Weekly", 9, 0, 30), timed("Daily", 10, 0, 15), allDay("Reunion")];
    assert.deepEqual(plain(after({}, feed, at(8, 0), "2026-12-08")), plain(before({}, feed, at(8, 0), "2026-12-08")));
});

test("the bar's feed file: events, why a fetch failed and since when the copy is old; garbage is nothing", () => {
    const C2 = load("../../kit/services/calendar.js", "feedFile", { E });
    assert.deepEqual(plain(C2.feedFile(JSON.stringify({ events: [allDay("Holiday")], error: "HTTP 503 Service Unavailable", fetched: "2026-12-08T07:00:00Z", day: "2026-12-08" }))),
        { events: [allDay("Holiday")], error: "HTTP 503 Service Unavailable", fetched: "2026-12-08T07:00:00Z" });
    assert.deepEqual(plain(C2.feedFile("{\"events\": [")), { events: [], error: "", fetched: "" });
    assert.deepEqual(plain(C2.feedFile("{}")), { events: [], error: "", fetched: "" });
});

test("the agenda's days: what overlaps today and the days after it, from the feed's wider window", () => {
    const M2 = load("../../parts/nextMeeting/meetings.js", "inAgenda", { E, Dur: {} });
    const day = 86400000;
    const evs = [
        timed("Yesterday", 9, 0, 30, { start: iso(at(9) - day), end: iso(at(9, 30) - day) }),
        timed("Late yesterday into today", 23, 0, 120, { start: iso(at(23) - day), end: iso(at(1)) }),
        timed("Today", 9, 0, 30),
        timed("Tomorrow", 9, 0, 30, { start: iso(at(9) + day), end: iso(at(9, 30) + day) }),
        allDay("All day yesterday", { start: "2026-12-07T00:00:00Z", end: "2026-12-08T00:00:00Z" }),
        allDay("Week off", { start: "2026-12-01T00:00:00Z", end: "2026-12-12T00:00:00Z" }),
        allDay("All day today"),
        timed("Next month", 9, 0, 30, { start: iso(at(9) + 30 * day), end: iso(at(9, 30) + 30 * day) })
    ];
    assert.deepEqual(M2.inAgenda(evs, at(12), 1).map(e => e.summary), ["Late yesterday into today", "Today", "Week off", "All day today"]);
    assert.deepEqual(M2.inAgenda(evs, at(12), 2).map(e => e.summary), ["Late yesterday into today", "Today", "Tomorrow", "Week off", "All day today"]);
});
