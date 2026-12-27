import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const dssrc = readFileSync(new URL("../../kit/qs/settings.js", import.meta.url), "utf8").replace(/^\.pragma library$/m, "");
const DS = new Function(dssrc + "; return { list };")();
const src = readFileSync(new URL("../../kit/bar/layout.js", import.meta.url), "utf8").replace(/^\.pragma library$/m, "").replace(/^\.import .*$/gm, "");
const L = new Function("DS", src + "; return { own, marks, isMark, widgets, zones, key, parse, serialize, read, changes, unused, place, move, zoneOf, turnOn, arrange, foldMargin, halves, steps, stateAt, need, fit };")(DS);
const wsrc = readFileSync(new URL("../../kit/bar/widget.js", import.meta.url), "utf8").replace(/^\.pragma library$/m, "");
const W = new Function(wsrc + "; return { expanded, folded };")();

const layout = { left: ["windowTitle"], center: ["weatherMoon", "time", "date"], right: ["tray"] };

test("moving inside a zone counts the zone without the moved widget", () => {
    assert.deepEqual(L.move(layout, "weatherMoon", "center", 2).center, ["time", "date", "weatherMoon"]);
});
test("moving to another zone takes it out of the old one", () => {
    const next = L.move(layout, "time", "right", 0);
    assert.deepEqual(next.center, ["weatherMoon", "date"]);
    assert.deepEqual(next.right, ["time", "tray"]);
});
test("taking one off the bar lists it as unused", () => {
    assert.deepEqual(L.unused(L.move(layout, "tray", "unused", 0), ["windowTitle", "time", "tray", "agenda"]), ["tray", "agenda"]);
});
test("an empty zone survives storing (an array; \",\" of before reads as empty too)", () => {
    assert.deepEqual(L.serialize([]), []);
    assert.deepEqual(L.parse(L.serialize([])), []);
    assert.deepEqual(L.parse(","), []);
});

const home = { left: ["windowTitle"], center: ["weatherMoon", "time", "date"], right: ["updateNews", "networkTraffic", "tray", "quickSettings"] };

test("switching a widget on puts it back after its neighbours from the default layout", () => {
    const now = { left: ["windowTitle"], center: ["time"], right: ["tray", "quickSettings"] };
    assert.deepEqual(L.turnOn(now, "networkTraffic", home).right, ["networkTraffic", "tray", "quickSettings"]);
    assert.deepEqual(L.turnOn(now, "date", home).center, ["time", "date"]);
    assert.deepEqual(L.turnOn(now, "weatherMoon", home).center, ["weatherMoon", "time"]);
});
test("a widget moved by hand keeps its neighbours' order", () => {
    const now = { left: ["windowTitle"], center: ["time"], right: ["quickSettings", "updateNews"] };
    assert.deepEqual(L.turnOn(now, "networkTraffic", home).right, ["quickSettings", "updateNews", "networkTraffic"]);
});
test("a drop-in goes to the end of the zone it asks for, right otherwise", () => {
    assert.deepEqual(L.turnOn(layout, "agenda", home, "left").left, ["windowTitle", "agenda"]);
    assert.deepEqual(L.turnOn(layout, "agenda", home).right, ["tray", "agenda"]);
});
test("a widget already on the bar stays where it is", () => {
    assert.equal(L.turnOn(layout, "time", home), layout);
    assert.equal(L.zoneOf(layout, "time"), "center");
    assert.equal(L.zoneOf(layout, "agenda"), "");
});

test("the built-in widgets: the bar's own first, then the widget parts by name, each with its page", () => {
    const parts = [{ id: "time", kind: "widget", name: "Time", icon: "schedule", store: "driftTime" }, { id: "dock", kind: "surface", name: "Dock" },
                   { id: "date", kind: "widget", name: "Date", icon: "calendar_today", store: "driftDate" }];
    assert.deepEqual(L.widgets(parts).map(w => w.id), ["workspaces", "tray", "date", "time"]);
    assert.equal(L.widgets(parts).find(w => w.id === "time").page, "driftTime");
    assert.equal(L.widgets([]).find(w => w.id === "tray").page, "driftBar");
});

// Separators and spacers: items like a widget, any number of each.
const bar = { left: ["windowTitle"], center: ["nextMeeting", "separator", "weatherMoon", "time", "date", "separator", "workTime"], right: ["diskSpace", "separator", "tray"] };

test("the zones are stored as leftItems, centerItems, rightItems, and read back", () => {
    assert.deepEqual(L.zones.map(L.key), ["leftItems", "centerItems", "rightItems"]);
    assert.deepEqual(L.read({ leftItems: "a, separator", centerItems: ",", rightItems: "spacer,b" }), { left: ["a", "separator"], center: [], right: ["spacer", "b"] });
    assert.deepEqual(L.read({ leftItems: ["a", "separator"], centerItems: [], rightItems: ["spacer", "b"] }), { left: ["a", "separator"], center: [], right: ["spacer", "b"] });
});
test("only the zones that changed are written", () => {
    const next = L.move(bar, "tray", "left", 0);
    assert.deepEqual(L.changes(bar, next), { leftItems: ["tray", "windowTitle"], rightItems: ["diskSpace", "separator"] });
    assert.deepEqual(L.changes(bar, bar), {});
});
test("a separator moves by its place, the other one stays", () => {
    const next = L.place(bar, "separator", { zone: "center", index: 5 }, { zone: "center", index: 0 });
    assert.deepEqual(next.center, ["separator", "nextMeeting", "separator", "weatherMoon", "time", "date", "workTime"]);
});
test("from the tray, a separator or spacer is one more; a widget is never there twice", () => {
    assert.deepEqual(L.place(bar, "spacer", null, { zone: "right", index: 0 }).right, ["spacer", "diskSpace", "separator", "tray"]);
    assert.deepEqual(L.place(bar, "separator", null, { zone: "left", index: 1 }).left, ["windowTitle", "separator"]);
    const twice = L.place(bar, "time", null, { zone: "left", index: 0 });
    assert.deepEqual([twice.left, twice.center.includes("time")], [["time", "windowTitle"], false]);
});
test("taking a separator off removes that one; taking a widget off lists it as unused", () => {
    const next = L.place(bar, "separator", { zone: "center", index: 1 }, { zone: "unused", index: 0 });
    assert.deepEqual(next.center, ["nextMeeting", "weatherMoon", "time", "date", "separator", "workTime"]);
    const off = L.place(bar, "tray", { zone: "right", index: 2 }, { zone: "unused", index: 0 });
    assert.deepEqual(L.unused(off, ["tray", "time"]), ["tray"]);
});
test("a stale place moves the widget anyway, never copies it", () => {
    const next = L.place(bar, "date", { zone: "center", index: 0 }, { zone: "right", index: 0 });
    assert.deepEqual([next.center.includes("date"), next.right[0]], [false, "date"]);
});
test("switched back on, a widget goes after its neighbours and the separator it had at home", () => {
    const home = { left: [], center: [], right: ["diskSpace", "separator", "tray", "separator", "quickSettings"] };
    const now = { left: [], center: [], right: ["diskSpace", "separator", "separator", "quickSettings"] };
    assert.deepEqual(L.turnOn(now, "tray", home).right, ["diskSpace", "separator", "tray", "separator", "quickSettings"]);
    const moved = { left: [], center: [], right: ["diskSpace", "quickSettings"] };
    assert.deepEqual(L.turnOn(moved, "tray", home).right, ["diskSpace", "tray", "quickSettings"]);
});

const view = (items, present) => L.arrange(items, items.map((id, i) => present ? present[i] : true));
test("widgets side by side are close and share a background; a separator splits them", () => {
    const a = view(["a", "b", "separator", "c"]);
    assert.deepEqual(a.map(o => o.shown), [true, true, true, true]);
    assert.deepEqual(a.map(o => o.close), [false, true, false, false]);
    assert.deepEqual([a[0].joinsAfter, a[1].joinsBefore, a[1].joinsAfter, a[3].joinsBefore], [true, true, false, false]);
    assert.deepEqual([a[2].from, a[2].to], [1, 3]);
});
test("a separator shows only between two widgets with room, once however many stand there", () => {
    assert.deepEqual(view(["separator", "a", "separator"]).map(o => o.shown), [false, true, false]);
    assert.deepEqual(view(["a", "separator", "separator", "b"]).map(o => o.shown), [true, true, false, true]);
    assert.deepEqual(view(["a", "separator", "x", "separator", "b"], [true, true, false, true, true]).map(o => o.shown), [true, true, false, false, true]);
    // Next Meeting without a meeting: no dot before the weather.
    assert.deepEqual(view(["nextMeeting", "separator", "weatherMoon"], [false, true, true]).map(o => o.shown), [false, false, true]);
});
test("the default right zone: a dot between Network Traffic and Performance while both show, none while Network Traffic hides", () => {
    const dsrc = readFileSync(new URL("../../parts/bar/defaults.js", import.meta.url), "utf8").replace(/^\.pragma library$/m, "");
    const right = L.parse(new Function(dsrc + "; return defaults;")().rightItems);
    const at = id => right.indexOf(id);
    const shown = (...ids) => right.map(id => L.isMark(id) || ids.includes(id));
    const marksBetween = a => a.slice(at("networkTraffic"), at("performanceMonitor") + 1).filter((o, i) => o.shown && o.id === "separator").length;
    // Disk Space shows only when a drive runs low.
    assert.equal(marksBetween(view(right, shown("networkTraffic", "performanceMonitor", "tray"))), 1);
    assert.equal(marksBetween(view(right, shown("networkTraffic", "diskSpace", "performanceMonitor", "tray"))), 1);
    const quiet = view(right, shown("performanceMonitor", "tray"));
    assert.equal(marksBetween(quiet), 0);
    assert.equal(quiet.filter(o => o.shown && o.id === "separator").length, 1, "only the one between Performance and the tray");
});
test("a spacer always shows and keeps its neighbours apart", () => {
    const a = view(["a", "spacer", "b"]);
    assert.deepEqual(a.map(o => [o.shown, o.close]), [[true, false], [true, false], [true, false]]);
    assert.deepEqual(view(["a", "spacer", "separator", "b"]).map(o => o.shown), [true, true, true, true]);
});

// Narrow bars: each half folds, then drops, its widgets with a short form, from the bar's
// end inward, until it fits; back only once settled, with the full width and a margin to spare.
const guess = 42;
// A half: `need` now, `room`; items in fold order as [cur, short, canFold] at state 0, present.
const half = (need, room, items) => ({
    need, room,
    items: items.map(([cur, short, canFold = true, extra = {}]) => ({ weight: 1, present: true, canFold, state: 0, cur, short, full: -1, ...extra }))
});
// The half after it reached `level`, as the bar would show it once it rested: the widths it planned.
function settle(h, level) {
    const items = h.items.map((it, i) => {
        const state = L.stateAt(h.items, i, level);
        const cur = state === 2 ? 0 : state === 1 ? (it.short >= 0 ? it.short : guess) : (it.state === 0 ? it.cur : Math.max(it.full, it.cur));
        return { ...it, state, cur, full: state >= 1 && it.state === 0 ? it.cur : it.full };
    });
    return { ...h, need: L.need(h, level, guess), items };
}

test("the order: from the bar's end inward, the side zone first, then the centre zone up to Time", () => {
    const h = L.halves({ left: ["workspaces", "windowTitle"], center: ["nextMeeting", "weatherMoon", "time", "workTime", "allDayEvents"], right: ["networkTraffic", "performanceMonitor"] }, 2);
    assert.deepEqual(h.left.map(o => o.item), ["workspaces", "windowTitle", "nextMeeting", "weatherMoon"]);
    assert.deepEqual(h.right.map(o => o.item), ["performanceMonitor", "networkTraffic", "allDayEvents", "workTime"]);
    assert.ok([...h.left, ...h.right].every(o => o.weight === 1));
});
test("the order without Time in the centre: every centre item in both halves, at half its width", () => {
    const h = L.halves({ left: [], center: ["a", "b"], right: [] }, -1);
    assert.deepEqual([h.left.map(o => o.item), h.right.map(o => o.item)], [["a", "b"], ["b", "a"]]);
    assert.ok([...h.left, ...h.right].every(o => o.weight === 0.5));
});
test("a half that fits folds nothing", () => {
    assert.equal(L.fit(half(800, 1000, [[280, 142], [269, 85]]), 0, true, guess), 0);
});
test("folding: the first in order first, only as many as it takes", () => {
    // 1100 in 1000: folding the first (280 -> 142) is enough.
    assert.equal(L.fit(half(1100, 1000, [[280, 142], [269, 85]]), 0, false, guess), 1);
    // 1200: both.
    assert.equal(L.fit(half(1200, 1000, [[280, 142], [269, 85]]), 0, false, guess), 2);
});
test("a widget set to Compact folds no further, and one with nothing to show takes no step's room", () => {
    const h = half(1100, 1000, [[60, 60, false], [280, 142]]);
    assert.equal(L.steps(h.items), 1 + 2);
    assert.deepEqual([0, 1].map(i => L.stateAt(h.items, i, 1)), [0, 1]);
    assert.equal(L.fit(h, 0, false, guess), 1);
    assert.equal(L.need(half(1000, 0, [[0, 30, true, { present: false }]]), 1, guess), 1000);
});
test("a short form not seen yet counts as an icon: the first fold takes no more than it must", () => {
    assert.equal(L.fit(half(1100, 1000, [[280, -1], [269, -1]]), 0, false, guess), 1);
});
test("everything short and still too wide: widgets drop out in the same order, the short ones too", () => {
    const h = half(1300, 760, [[280, 142], [269, 85], [60, 60, false]]);
    const level = L.fit(h, 0, false, guess);
    assert.equal(level, 2 + 2);
    assert.deepEqual(h.items.map((_, i) => L.stateAt(h.items, i, level)), [2, 2, 0]);
    // Not even then: every step taken (the bar cuts the side zone off at its inner end).
    assert.equal(L.fit(half(2000, 100, [[280, 142]]), 0, false, guess), 2);
});
test("hysteresis: back only once settled, with the full width it had and the margin to spare", () => {
    let h = settle(half(1100, 1000, [[280, 142], [269, 85]]), 1);
    assert.equal(h.need, 962);
    // A little more room is not enough: the full width (+138) and the margin must fit.
    h = { ...h, room: 1000 + 30 };
    assert.equal(L.fit(h, 1, true, guess), 1);
    h = { ...h, room: 1100 + L.foldMargin - 1 };
    assert.equal(L.fit(h, 1, true, guess), 1);
    h = { ...h, room: 1100 + L.foldMargin };
    assert.equal(L.fit(h, 1, false, guess), 1, "not before the bar settled");
    assert.equal(L.fit(h, 1, true, guess), 0);
});
test("no flicker: unfolding never lands on a width that folds again", () => {
    for (let room = 700; room < 1300; room += 7) {
        let h = half(1200, room, [[280, 142], [269, 85]]);
        let level = L.fit(h, 0, false, guess);
        h = settle(h, level);
        const back = L.fit(h, level, true, guess);
        const again = settle(h, back);
        assert.equal(L.fit(again, back, false, guess), back, `room ${room}`);
    }
});
test("a pill that came while dropped, its width never seen, does not blink in and out", () => {
    // Performance Monitor got busy on a full laptop bar: dropped at once, 0 px now, no full or short
    // width seen, a stale full width from when it folded with nothing to show (12). Its natural
    // width now (`nat`, the pill's content laid out while dropped) is 90.
    const dropped = (room, nat) => ({
        need: 950, room,
        items: [{ weight: 1, present: true, canFold: true, state: 2, cur: 0, short: -1, full: 12, nat }]
    });
    // No room for its 90 px: it stays out, settled or not (it showed for one frame, then dropped again).
    assert.equal(L.fit(dropped(1000, 90), 2, true, guess), 2);
    // Without a natural width it still counts as an icon, never as 0 px.
    assert.equal(L.fit(dropped(950 + guess - 1 + L.foldMargin, 0), 2, true, guess), 2);
    // One px short of its natural width and the margin: still out.
    assert.equal(L.fit(dropped(950 + 89 + L.foldMargin, 90), 2, true, guess), 2);
    // Room enough: back, planned with at least its natural width.
    assert.equal(L.fit(dropped(950 + 200, 90), 2, true, guess), 0);
});
test("content that got narrower while folded: back once its new full width fits with the margin", () => {
    // Folded at 280 (1100 in 1000, 962 folded); its content shrank by 80, so its full form is 200 now.
    let h = settle(half(1100, 1000, [[280, 142], [269, 85]]), 1);
    h = { ...h, items: h.items.map((it, i) => i === 0 ? { ...it, full: 200 } : it) };
    assert.equal(L.need(h, 0, guess), 1020);
    h = { ...h, room: 1020 + L.foldMargin - 1 };
    assert.equal(L.fit(h, 1, true, guess), 1);
    h = { ...h, room: 1020 + L.foldMargin };
    assert.equal(L.fit(h, 1, true, guess), 0);
    // Numbers that change by a few pixels: unfolded with the margin, a few px more fold nothing.
    const back = settle(h, 0);
    for (const grow of [1, 5, L.foldMargin])
        assert.equal(L.fit({ ...back, need: back.need + grow }, 0, false, guess), 0, `+${grow}`);
});
test("a widget the bar folds shows as Compact, whatever its own display says", () => {
    const conf = { display: "hover", other: 1 };
    assert.deepEqual(W.folded(conf, true), { display: "compact", other: 1 });
    assert.equal(W.folded(conf, false), conf);
    assert.equal(W.expanded(W.folded({ display: "full" }, true).display, true, false), false);
});
