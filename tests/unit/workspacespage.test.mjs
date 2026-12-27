// Unit tests for parts/workspaces/workspaces.js (the page's monitor list logic) and parts/idle/idle.js.
// Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import { loadDuration } from "./clock-lib.mjs";

function load(file, exports) {
    const ctx = { Dur: loadDuration() };
    vm.runInNewContext(readFileSync(new URL(file, import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "").replace(/^\.import .*$/gm, "") + `\nthis.X = { ${exports} };`, ctx);
    return ctx.X;
}
function plain(v) {
    return JSON.parse(JSON.stringify(v));
}
const W = load("../../parts/workspaces/workspaces.js", "connected, entries, leftover, matches, add, remove, removeAt, update, reorder, problems, range, title, swapPairs, descOf, modelOf, defaultId, positionOf");
const I = load("../../parts/idle/idle.js", "options, lidText");

const mons = [
    { name: "DP-2", model: "B", description: "Maker B 0002 (DP-2)", x: 2560, y: 0 },
    { name: "DP-1", model: "A", description: "Maker A 0001 (DP-1)", x: 0, y: 0 },
    { name: "DP-3", model: "off", description: "Maker C 0003", disabled: true, x: 0, y: 0 },
    { name: "eDP-1", model: "0x0002", description: "SMP 0x0002", x: 5120, y: 0 },
];

test("connected: enabled, left to right, without the connector suffix", () => {
    const c = W.connected(mons);
    assert.deepEqual(c.map(m => m.desc), ["Maker A 0001", "Maker B 0002", "SMP 0x0002"]);
    assert.equal(c[0].label, "A");
});

test("entries keep unknown fields and fill defaults; add, remove, reorder", () => {
    const list = W.entries([{ desc: "desc:Maker A 0001", names: ["web"], extra: 1 }, "x", { desc: "" }]);
    assert.equal(list.length, 1);
    assert.deepEqual([list[0].desc, list[0].default, list[0].persistent, list[0].extra], ["Maker A 0001", 21, false, 1]);
    const c = W.connected(mons);
    const two = W.add(list, c[1]);
    assert.equal(two.length, 2);
    assert.equal(W.add(two, c[1]).length, 2, "no duplicate");
    assert.equal(W.remove(two, c[0]).length, 1);
    assert.deepEqual(W.reorder(two, [1, 0]).map(e => e.desc), ["Maker B 0002", "Maker A 0001"]);
    assert.equal(W.title(two[0], c), "A");
    assert.equal(W.title({ desc: "Zenit Communications Inc ZEN PZ270Q ABC123456789" }, c), "ZEN PZ270Q");
    assert.equal(W.range(1, two[1]), "Workspaces 101–150, default 121");
});

test("a stored monitor not connected is named by its model, never its serial", () => {
    assert.equal(W.modelOf("Zenit Communications Inc ZEN PZ270Q ABC123456789"), "ZEN PZ270Q");
    assert.equal(W.modelOf("MEGA-VIEW TECHNOLOGY CO. LTD. MV27Q28G 12345F000000"), "MV27Q28G");
    assert.equal(W.modelOf("Larkin Group Limited L27q-35 ABCD1234"), "L27q-35");
    assert.equal(W.modelOf("Acme Inc. ACME U2700Q 1AB2CD3"), "ACME U2700Q");
    assert.equal(W.modelOf("SMP 0x0002"), "0x0002");
    assert.equal(W.modelOf("Panel"), "Panel");
    // Swap keys name them the same way.
    const list = W.entries([{ desc: "Zenit Communications Inc ZEN PZ270Q ABC123456789" }, { desc: "Larkin Group Limited L27q-35 ABCD1234" }]);
    assert.equal(W.swapPairs(list, [])[0].text, "ZEN PZ270Q ↔ L27q-35");
});

test("the Default field shows the real id and stores the place in the block", () => {
    const e = W.entries([{ desc: "a" }])[0];
    assert.equal(W.defaultId(1, e), 121);
    assert.equal(W.positionOf(1, 121), 21);
    assert.equal(W.positionOf(0, 1), 1);
});

test("names: parsing and problems (repeat, bad character, off the block)", () => {
    const list = W.entries([{ desc: "a", names: ["web", "ide"] }, { desc: "b", names: ["web", 'q"x'] }, { desc: "c", default: 50, names: ["x", "y"] }]);
    assert.deepEqual(plain(W.problems(list).map(p => `${p.index}:${p.name}`)), ["1:web", '1:q"x', "2:y"]);
});

test("names before the default and kept names: same checks as apply.py", () => {
    const list = W.entries([{ desc: "a", default: 3, names: ["ide"], namesBefore: ["x", "y", "notes", "ide"], keep: ["notes", "z"] }]);
    assert.deepEqual(plain(list[0].namesBefore), ["x", "y", "notes", "ide"]);
    assert.deepEqual(plain(W.problems(list).map(p => `${p.name}: ${p.why}`)), ["ide: is used on another monitor or twice", "x: does not fit in the block", "z: is not one of this monitor's names"]);
    assert.deepEqual(plain(W.entries([{ desc: "b" }])[0].keep), []);
});

test("swap keys name the monitors they swap", () => {
    const c = W.connected(mons);
    const list = W.entries([{ desc: "Maker A" }, { desc: "Maker B" }]);
    assert.deepEqual(plain(W.swapPairs(list, c).map(p => p.key)), ["A"]);
    assert.equal(W.swapPairs(list, c)[0].text, "A ↔ B");
});

test("idle options: a hand-set value stays a choice, Never first", () => {
    assert.deepEqual(plain(I.options([0, 5, 15], 15).map(o => o.label)), ["Never", "5 min", "15 min"]);
    assert.deepEqual(plain(I.options([0, 5, 15], 7).map(o => o.value)), [0, 5, 7, 15]);
    assert.equal(I.options([0, 60, 120], 90)[2].label, "1 h 30 min");
    assert.equal(I.options([0, 60, 120], 120)[2].label, "2 h");
    assert.match(I.lidText("screenOff"), /own screen/);
});

test("entries without a usable desc are left over, not lost", () => {
    const raw = [{ desc: "a" }, { desc: 5 }, { names: ["x"] }, "junk"];
    assert.equal(W.entries(raw).length, 1);
    assert.equal(plain(W.leftover(raw)).length, 3);
});
