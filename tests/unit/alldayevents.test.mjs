// Unit tests for parts/allDayEvents/allday.js. Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const source = file => readFileSync(new URL(file, import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "").replace(/^\.import .*$/gm, "");
const load = (file, names, ctx = {}) => {
    vm.runInNewContext(source(file) + `\nthis.X = { ${names} };`, ctx);
    return ctx.X;
};
const E = load("../../kit/services/calendar-events.js", "parse, date, startMs, endMs, cancelled");
const A = load("../../parts/allDayEvents/allday.js", "titles, entries, shortForm");
const C = load("../../kit/services/calendar.js", "rules, clean", { E, DS: load("../../kit/qs/settings.js", "list") });
const clean = (evs, conf) => C.clean(evs, C.rules({ cancelledPrefixes: "", hideTitles: "", stripPattern: "", ...conf }));

test("all-day events: today's, multi-day ones up to the day before their end, cleaned and unique", () => {
    const evs = [
        { allDay: true, summary: "Birthday (Monday)", start: "2026-12-08T00:00:00Z", end: "2026-12-09T00:00:00Z" },
        { allDay: true, summary: "Birthday (Monday)", start: "2026-12-08T00:00:00Z", end: "2026-12-09T00:00:00Z" },
        { allDay: true, summary: "Trip", start: "2026-12-07T00:00:00Z", end: "2026-12-10T00:00:00Z" },
        { allDay: true, summary: "Ended", start: "2026-12-06T00:00:00Z", end: "2026-12-08T00:00:00Z" },
        { allDay: true, summary: "Canceled: Party", start: "2026-12-08T00:00:00Z" },
        { allDay: false, summary: "Meeting", start: "2026-12-08T09:00:00Z" }
    ];
    const conf = { cancelledPrefixes: "Canceled" };
    assert.deepEqual([...A.titles(clean(evs, { ...conf, stripPattern: " *\\((Monday|Tuesday)\\)$" }), "2026-12-08")], ["Birthday", "Trip"]);
    assert.deepEqual([...A.titles(clean(evs, conf), "2026-12-08")], ["Birthday (Monday)", "Trip"]);
    assert.deepEqual([...A.titles(clean(evs, { ...conf, stripPattern: "(unclosed" }), "2026-12-08")], ["Birthday (Monday)", "Trip"]);
    assert.deepEqual([...A.titles(clean(evs, { ...conf, hideTitles: "Trip" }), "2026-12-08")], ["Birthday (Monday)"]);
});

test("entries: the range of a multi-day event, none for a one-day one", () => {
    const evs = [
        { allDay: true, summary: "Trip", start: "2026-12-07T00:00:00Z", end: "2026-12-10T00:00:00Z" },
        { allDay: true, summary: "Holiday: Anna", start: "2026-12-08T00:00:00Z", end: "2026-12-09T00:00:00Z" }
    ];
    assert.deepEqual(JSON.parse(JSON.stringify(A.entries(evs, "2026-12-08"))), [
        { title: "Holiday: Anna", from: "", to: "" },
        { title: "Trip", from: "2026-12-07", to: "2026-12-09" }
    ]);
    assert.deepEqual([...A.entries([], "2026-12-08")], []);
});

test("short form: before the first colon, else cut short, head + tail is the title", () => {
    const f = (t, n = 12) => JSON.parse(JSON.stringify(A.shortForm(t, n)));
    assert.deepEqual(f("Holiday: Anna"), { head: "Holiday", tail: ": Anna", cut: false });
    assert.deepEqual(f("Holiday : A: B"), { head: "Holiday", tail: " : A: B", cut: false });
    assert.deepEqual(f("Offsite"), { head: "Offsite", tail: "", cut: false });
    assert.deepEqual(f("Company offsite in Berlin"), { head: "Company", tail: " offsite in Berlin", cut: true });
    assert.deepEqual(f("Supercalifragilistic"), { head: "Supercalifra", tail: "gilistic", cut: true });
    assert.deepEqual(f(": no head, long title"), { head: ": no head,", tail: " long title", cut: true });
    assert.equal(f("A: b").head + f("A: b").tail, "A: b");
});

test("several events: each has its own short form, none gives no entries", () => {
    const evs = [
        { allDay: true, summary: "Birthday: Bob", start: "2026-12-08T00:00:00Z" },
        { allDay: true, summary: "Holiday: Alice", start: "2026-12-08T00:00:00Z" }
    ];
    const heads = A.entries(evs, "2026-12-08").map(e => A.shortForm(e.title, 12).head);
    assert.deepEqual([...heads], ["Birthday", "Holiday"]);
    assert.equal(A.entries(evs, "2026-12-09").length, 0);
});

test("defaults: the pill is short out of the box and opens on hover, the pill shows Holiday", () => {
    const D = load("../../parts/allDayEvents/defaults.js", "defaults");
    const W = load("../../kit/bar/widget.js", "withBase, expanded");
    const conf = W.withBase(D.defaults);
    assert.equal(conf.display, "hover");
    assert.equal(W.expanded(conf.display, false, false), false);
    assert.equal(W.expanded(conf.display, true, false), true);
    assert.equal(W.expanded(conf.display, true, true), false);
    assert.equal(W.expanded(conf.display, false, true), false);
    assert.equal(W.expanded("full", false, true), true);
    assert.equal(W.expanded("compact", true, true), false);
    assert.equal(W.withBase({ ...D.defaults, display: "full" }).display, "full");
    const [entry] = A.entries([{ allDay: true, summary: "Holiday: Anna", start: "2026-12-08T00:00:00Z", end: "2026-12-09T00:00:00Z" }], "2026-12-08");
    assert.equal(A.shortForm(entry.title, D.shortChars).head, "Holiday");
});
