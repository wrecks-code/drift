// Unit tests for parts/weatherMoon/tonight.js: what the sky popout lists for tonight.
// Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import { loadClock, loadDates, deDE } from "./clock-lib.mjs";

const pad = n => String(n).padStart(2, "0");
const ctx = vm.createContext({
    Clock: loadClock(),
    Dates: loadDates()
});
vm.runInContext(readFileSync(new URL("../../parts/weatherMoon/tonight.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "").replace(/^\.import .*$/gm, "") + "\nthis.T = { skyTonight, direction, fmtDayShort, clearAt, eveningEnd };", ctx);
const T = ctx.T;
const at = (h, m = 0, day = 6) => vm.runInContext(`new Date(2026, 11, ${day}, ${h}, ${m})`, ctx);
const plain = x => JSON.parse(JSON.stringify(x));
const hour = (h, code, day = 6) => ({ rawTime: `2026-12-${pad(day)}T${pad(h)}:00`, wCode: code });

const now = at(18);
const planet = (name, h, magnitude = -2, azimuth = 225) => ({ name, magnitude, best: { date: at(h), azimuth } });

test("planets and ISS tonight, bright ones only, in time order with a direction", () => {
    const sky = { planets: [planet("Jupiter", 22), planet("Venus", 19), planet("Uranus", 21, 5.7)], events: [] };
    const iss = [{ start: at(20, 15), startAzimuth: 300 }];
    const r = plain(T.skyTonight(sky, iss, now, []));
    assert.deepEqual(r.rows.map(x => [x.label, x.value]), [["Venus", "19:00  ·  southwest"], ["ISS", "20:15  ·  from the northwest"], ["Jupiter", "22:00  ·  southwest"]]);
    assert.equal(r.cloudy, false);
    // The time format of Region & Location.
    assert.equal(plain(T.skyTonight(sky, iss, now, [], { timeFormat: "h:mm AP" })).rows[1].value, "8:15 PM  ·  from the northwest");
});

test("hidden by clouds: not listed, and said so when nothing else is left", () => {
    const sky = { planets: [planet("Jupiter", 22)], events: [] };
    const r = plain(T.skyTonight(sky, [], now, [hour(22, 3)]));
    assert.deepEqual(r.rows, []);
    assert.equal(r.cloudy, true);
    assert.equal(T.skyTonight(sky, [], now, [hour(22, 2)]).rows.length, 1);
});

test("only until midnight; after midnight until 6:00", () => {
    const sky = { planets: [planet("Mars", 17), { name: "Saturn", magnitude: 0, best: { date: at(1, 0, 7), azimuth: 180 } }], events: [] };
    assert.equal(T.skyTonight(sky, [], now, []).rows.length, 0);
    assert.equal(T.eveningEnd(at(2)).getHours(), 6);
    assert.equal(T.skyTonight(sky, [], at(0, 30, 7), []).rows.length, 1);
});

test("events when close: meteor peak with its rate, eclipses, supermoon; at most four rows", () => {
    const ev = (title, day, detail = "") => ({ title, detail, date: at(21, 0, day) });
    const sky = { planets: [], events: [ev("Geminids peak", 7, "~120 meteors per hour"), ev("Total lunar eclipse", 20, "Visible from here"), ev("Partial lunar eclipse", 21, "Not visible here"), ev("Annular solar eclipse", 30), ev("Full moon (supermoon)", 9), ev("Quadrantids peak", 30)] };
    const r = plain(T.skyTonight(sky, [], now, []));
    assert.deepEqual(r.rows.map(x => x.label), ["Geminids", "Supermoon", "Lunar eclipse", "Solar eclipse"]);
    assert.equal(r.rows[0].value, "tomorrow night  ·  up to 120 per hour");
});

test("helpers", () => {
    assert.equal(T.direction(0), "north");
    assert.equal(T.direction(359), "north");
    assert.equal(T.direction(90), "east");
    assert.equal(T.fmtDayShort(at(23), now), "tonight");
    assert.equal(T.fmtDayShort(at(21, 0, 8), now), "Tue 8 Dec");
    // In the language of dates, not the system's.
    assert.equal(T.fmtDayShort(at(21, 0, 8), now, { locale: deDE }), "Di. 8. Dez.");
    assert.deepEqual(plain(T.skyTonight(null, [], now, [])), { rows: [], cloudy: false });
});
