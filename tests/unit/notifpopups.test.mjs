// Unit tests for surfaces/notifications/popups.js (drift · Notifications: position, the low
// priority time, how a popup shows its time left: water, a bar or nothing).
// Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const ctx = {};
vm.runInNewContext(readFileSync(new URL("../../surfaces/notifications/popups.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "") +
    "\nthis.X = { POSITIONS, place, lowTimeout, fraction, stepped, STEP_MS, TIME_LEFT, timeLeftStyle, deckRaise, onWay };", ctx);
const P = ctx.X;
const plain = v => JSON.parse(JSON.stringify(v));

test("position: top right, top centre, bottom right, bottom centre; anything else is top right", () => {
    assert.deepEqual(plain(P.POSITIONS), ["topRight", "top", "bottomRight", "bottom"]);
    assert.deepEqual(plain(P.place("topRight")), { position: "topRight", top: true, bottom: false, right: true, newestAtBottom: false, deck: false, from: "right", offset: 0 });
    assert.deepEqual(plain(P.place("top")), { position: "top", top: true, bottom: false, right: false, newestAtBottom: false, deck: false, from: "top", offset: 0 });
    assert.deepEqual(plain(P.place("bottomRight")), { position: "bottomRight", top: false, bottom: true, right: true, newestAtBottom: true, deck: false, from: "right", offset: 0 });
    assert.deepEqual(plain(P.place("bottom")), { position: "bottom", top: false, bottom: true, right: false, newestAtBottom: false, deck: true, from: "bottom", offset: 0 });
    assert.equal(P.place("left").position, "topRight");
    assert.equal(P.place(undefined).position, "topRight");
});

test("distance from the edge: px on top of the preset, 0 to 400, anything else 0", () => {
    assert.equal(P.place("bottomRight", 64).offset, 64);
    assert.equal(P.place("top", "32").offset, 32);
    assert.equal(P.place("topRight", 1000).offset, 400);
    assert.equal(P.place("topRight", -5).offset, 0);
    assert.equal(P.place("topRight", "garbage").offset, 0);
    assert.equal(P.place("topRight").offset, 0);
    assert.equal(P.place("bottomRight", 128).bottom, true);
});

test("the stack: above the screen's edge, a taller dock pushes it up, the distance comes on top", () => {
    assert.equal(P.deckRaise(1440, 0, 0), 274);
    assert.equal(P.deckRaise(1440, 64, 0), 338);
    assert.equal(P.deckRaise(1080, 0, 200), 224);
});

test("the way to another monitor leads over the ones between", () => {
    const row = [0, 1, 2].map(i => ({ name: "M" + i, x: i * 2560, y: 0, width: 2560, height: 1440 }));
    const at = i => ({ x: i * 2560 + 1280, y: 1195 });
    assert.deepEqual(plain(P.onWay(row, at(0), at(1))), ["M0", "M1"]);
    assert.deepEqual(plain(P.onWay(row, at(2), at(0))), ["M2", "M1", "M0"]);
});

test("low priority: about two thirds of Stay for, at least 3 s, never longer, until closed stays", () => {
    assert.equal(P.lowTimeout(8), 5);
    assert.equal(P.lowTimeout(15), 9);
    assert.equal(P.lowTimeout(5), 3);
    assert.equal(P.lowTimeout(3), 3);
    assert.equal(P.lowTimeout(2), 2);
    assert.equal(P.lowTimeout(0), 0);
    assert.equal(P.lowTimeout("8"), 5);
});

test("time left: a share of the timeout, none (-1) for a popup that stays until closed", () => {
    assert.equal(P.fraction(4000, 8000), 0.5);
    assert.equal(P.fraction(9000, 8000), 1);
    assert.equal(P.fraction(-5, 8000), 0);
    assert.equal(P.fraction(1000, 0), -1);
    assert.equal(P.fraction(1000, undefined), -1);
});

test("reduce motion: the bar drops in whole steps, never below the time left", () => {
    assert.equal(P.STEP_MS, 1000);
    assert.equal(P.stepped(7400, 8000), 1);
    assert.equal(P.stepped(7000, 8000), 7 / 8);
    assert.equal(P.stepped(1, 8000), 1 / 8);
    assert.equal(P.stepped(0, 8000), 0);
    assert.equal(P.stepped(500, 0), -1);
});

test("time left as: water (the default), light, tint, bar or off", () => {
    assert.deepEqual(plain(P.TIME_LEFT), ["water", "light", "tint", "bar", "off"]);
    assert.equal(P.timeLeftStyle("bar"), "bar");
    assert.equal(P.timeLeftStyle("light"), "light");
    assert.equal(P.timeLeftStyle("tint"), "tint");
    assert.equal(P.timeLeftStyle("off"), "off");
    assert.equal(P.timeLeftStyle(""), "water");
    assert.equal(P.timeLeftStyle(undefined), "water");
    assert.equal(P.timeLeftStyle("waves"), "water");
});
