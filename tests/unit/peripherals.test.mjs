import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const src = readFileSync(new URL("../../kit/services/peripherals.js", import.meta.url), "utf8").replace(/^\.pragma library$/m, "");
const D = new Function(src + "; return { kindOf, glyph, wordsFrom, controllerFrom, low, value, spoken, sorted, inPill, alertStep, message };")();
const dev = (id, level, extra) => Object.assign({ id: id, name: id, kind: "mouse", level: level, word: "", charging: false }, extra || {});

test("UPower's types become kinds; power supplies and the laptop's battery do not", () => {
    assert.equal(D.kindOf("Gaming Input"), "controller");
    assert.equal(D.kindOf("GamingInput"), "controller");
    assert.equal(D.kindOf("Mouse"), "mouse");
    for (const t of ["Battery", "Ups", "Line Power", "Unknown", ""])
        assert.equal(D.kindOf(t), "", t);
});

test("a device that only knows steps shows the word, not UPower's made-up percentage", () => {
    const words = D.wordsFrom("hidpp_battery_0\t6\nps-controller\t1\n\nx\t3\n");
    assert.deepEqual(words, { hidpp_battery_0: "Normal", x: "Low" });
    assert.equal(D.value(dev("m", 55, { word: "Normal" })), "Normal");
    assert.equal(D.value(dev("m", 55)), "55%");
    assert.equal(D.value(dev("m", -1)), "");
    assert.equal(D.low(dev("m", 10, { word: "Low" }), 5), true, "the word decides, not the line");
    assert.equal(D.low(dev("m", 10, { word: "Normal" }), 20), false);
});

test("the reader's lines", () => {
    assert.deepEqual(D.controllerFrom('{"connected": true, "level": 80, "charging": true}', "Pad"), { id: "controller", name: "Pad", kind: "controller", level: 80, word: "", charging: true });
    assert.equal(D.controllerFrom('{"connected": true, "level": null, "charging": false}', "Pad").level, -1);
    assert.equal(D.controllerFrom('{"connected": false}', "Pad"), null);
    assert.equal(D.controllerFrom("nonsense", "Pad"), null);
});

test("the pill: a controller always, the others by the setting", () => {
    const list = D.sorted([dev("mouse", 80), dev("board", 12), dev("pad", 90, { kind: "controller" })]);
    assert.deepEqual(list.map(d => d.id), ["pad", "board", "mouse"]);
    const ids = others => D.inPill(list, others, 20).map(d => d.id);
    assert.deepEqual(ids("low"), ["pad", "board"]);
    assert.deepEqual(ids("always"), ["pad", "board", "mouse"]);
    assert.deepEqual(ids("never"), ["pad"]);
});

test("low is said in words, charging is not low", () => {
    assert.equal(D.spoken(dev("m", 10), 20), "10%, low");
    assert.equal(D.spoken(dev("m", 10, { charging: true }), 20), "10%, charging");
    assert.equal(D.spoken(dev("m", 10, { word: "Low" }), 20), "Low");
    assert.equal(D.spoken(dev("m", -1), 20), "Connected");
});

test("one warning per discharge, also when the device goes and comes back", () => {
    let r = D.alertStep({}, [dev("m", 25)], 20);
    assert.equal(r.send.length, 0);
    r = D.alertStep(r.told, [dev("m", 20)], 20);
    assert.deepEqual(r.send.map(D.message), [{ summary: "m: battery low", body: "20% left", icon: "battery-caution" }]);
    r = D.alertStep(r.told, [], 20);
    r = D.alertStep(r.told, [dev("m", 18)], 20);
    assert.equal(r.send.length, 0, "switched off and on");
    r = D.alertStep(r.told, [dev("m", 23)], 20);
    r = D.alertStep(r.told, [dev("m", 20)], 20);
    assert.equal(r.send.length, 0, "a level that wavers at the line");
    r = D.alertStep(r.told, [dev("m", 19, { charging: true })], 20);
    r = D.alertStep(r.told, [dev("m", 19)], 20);
    assert.equal(r.send.length, 1, "after charging");
});
