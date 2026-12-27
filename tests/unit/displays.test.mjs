// Unit tests for parts/displays/displays.js: monitors as the Displays page words them.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const ctx = {};
vm.runInNewContext(readFileSync(new URL("../../parts/displays/displays.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "") + "\nthis.D = { ordered, title, summary, loadsMonitors, controls, signature, picture, sides, pictures, staysOn, overridden, profileRows };", ctx);
const D = ctx.D;

const m = (model, x, extra = {}) => ({ name: "DP-1", model, width: 2560, height: 1440, refreshRate: 74.99, x, y: 0, scale: 1, vrr: false, disabled: false, currentFormat: "XRGB8888", colorManagementPreset: "srgb", ...extra });

test("ordered left to right, switched off last; three in a row are named by place", () => {
    const list = D.ordered([m("C", 5120), m("off", 0, { disabled: true }), m("A", 0), m("B", 2560)]);
    assert.deepEqual([0, 1, 2, 3].map(i => D.title(list, i)), ["Left  ·  A", "Middle  ·  B", "Right  ·  C", "off"]);
});

test("one monitor, or stacked ones, get no place name", () => {
    assert.equal(D.title([m("A", 0)], 0), "A");
    assert.equal(D.title([m("A", 0), m("B", 0, { y: 1440 })], 1), "B");
});

test("summary: mode, scale, position, colour, VRR", () => {
    assert.equal(D.summary(m("A", 0, { scale: 1.25, vrr: true, colorManagementPreset: "hdr", currentFormat: "XRGB2101010" })),
        "2560 × 1440  ·  75 Hz  ·  scale 1.25  ·  at 0, 0  ·  HDR, 10-bit  ·  VRR on");
    assert.equal(D.summary(m("A", 0, { disabled: true })), "Off");
});

test("loadsMonitors: a live require, not a commented one", () => {
    assert.ok(D.loadsMonitors('x = 1\nrequire("monitors")\n'));
    assert.ok(D.loadsMonitors("  require 'monitors'"));
    assert.ok(!D.loadsMonitors('-- require("monitors")'));
    assert.ok(!D.loadsMonitors('require("monitors-old")'));
    assert.ok(D.loadsMonitors('local ok = pcall(require, "drift")'));
    assert.ok(!D.loadsMonitors('-- require("drift")'));
});

const full = (extra = {}) => m("A", 0, {
    availableModes: ["2560x1440@59.95Hz", "2560x1440@60.00Hz", "2560x1440@75.00Hz", "1920x1080@60.00Hz", "1920x1080@50.00Hz", "1024x768@60.00Hz"],
    hardwareDetails: { vrrCapable: true, hdr: true }, settings: { vrr: 0, cm: "srgb", bitdepth: 8 }, ...extra
});
const row = (list, title) => list.find(r => r.title === title);
const labels = r => r.options.map(o => o.label);
const current = r => r.options.find(o => o.current)?.value;

test("controls: usual resolutions, one entry per rate, scales that divide", () => {
    const rows = D.controls(full());
    assert.deepEqual([...labels(row(rows, "Resolution"))], ["2560 × 1440", "1920 × 1080"]);
    assert.deepEqual([...labels(row(rows, "Refresh rate"))], ["60 Hz", "75 Hz"]);
    assert.equal(current(row(rows, "Refresh rate")), "2560x1440@75.00");
    assert.equal(row(rows, "Resolution").options[1].value, "1920x1080@60.00");
    assert.ok(!labels(row(rows, "Scale")).includes("1.5"));
    assert.deepEqual([...labels(row(rows, "Colour"))], ["SDR", "SDR, EDID colours", "HDR"]);
});

test("controls: only what the monitor can, and what it runs is always listed", () => {
    const rows = D.controls(full({ hardwareDetails: {}, settings: { vrr: 0, cm: "wide", bitdepth: 10 } }));
    assert.ok(!row(rows, "Variable refresh rate (VRR)"));
    assert.deepEqual([...labels(row(rows, "Colour"))], ["SDR", "SDR, EDID colours", "Wide"]);
    assert.equal(current(row(rows, "Colour depth")), "10");
    assert.equal(D.controls(full({ disabled: true })).length, 0);
});

test("signature ignores focus and workspaces", () => {
    assert.equal(D.signature([full({ focused: true })]), D.signature([full({ focused: false })]));
    assert.notEqual(D.signature([full()]), D.signature([full({ scale: 2 })]));
});

// The arrangement: three in a row, one of them turned, one mirroring, one off.
const desk = () => [
    m("A", 0, { id_description: "Maker A" }),
    m("B", 2560, { id_description: "Maker B", y: -2560, transform: 1 }),
    m("C", 0, { id_description: "Maker C", y: 1440 }),
    m("D", 0, { id_description: "Maker D", mirrorOf: "0", mirror_description: "Maker A" }),
    m("E", 0, { id_description: "Maker E", disabled: true })
];

test("picture: active monitors at their places, scaled to fit, mirrors named on their source", () => {
    const boxes = D.picture(desk(), 400, 200);
    assert.deepEqual(boxes.map(b => b.label), ["A", "B", "C"]);
    const [a, b, c] = boxes;
    assert.ok(c.y > a.y && c.x === a.x, "C is below A");
    assert.ok(b.height > b.width, "B is turned upright");
    assert.ok(b.x >= a.x + a.width && b.y < a.y, "B is right of A and reaches higher");
    assert.deepEqual([...a.mirrors], ["D"]);
    assert.ok(boxes.every(x => x.x >= 0 && x.y >= 0 && x.x + x.width <= 400 && x.y + x.height <= 200));
});

test("sides: one row per other active monitor, the side it has now marked", () => {
    const list = desk();
    const rows = D.sides(list[2], list);
    assert.deepEqual([...rows.map(r => r.title)], ["A", "B"]);
    assert.deepEqual([...rows[0].options.map(o => o.value)], ["left-of:Maker A", "right-of:Maker A", "above:Maker A", "below:Maker A"]);
    assert.equal(rows[0].options.find(o => o.current)?.label, "Below");
    assert.equal(rows[1].options.find(o => o.current), undefined, "C does not touch B");
    const twins = [0, 1, 2].map(i => ({ id_description: "Maker X " + i, model: "X", name: "DP-" + i, x: i * 1000, y: 0, width: 1000, height: 500, scale: 1, transform: 0 }));
    assert.deepEqual([...D.sides(twins[0], twins)].map(o => o.title), ["Middle  ·  X", "Right  ·  X"], "two of one model say where they stand");
    assert.equal(D.sides(list[3], list).length, 0, "a mirror has no place of its own");
});

test("pictures and staying on: mirroring by description, never the last monitor or a mirrored one", () => {
    const list = desk();
    assert.deepEqual([...D.pictures(list[3], list).map(o => o.value)], ["none", "Maker A", "Maker B", "Maker C"]);
    assert.equal(D.pictures(list[3], list).find(o => o.current).value, "Maker A");
    assert.equal(D.staysOn(list[0], list), "Another monitor shows its picture.");
    assert.equal(D.staysOn(list[1], list), "");
    assert.equal(D.staysOn(list[0], [m("A", 0, { id_description: "Maker A" })]), "It is the only monitor on.");
    assert.equal(D.summary(list[3], list), "Same picture as A");
    assert.match(D.summary(list[1]), /turned 90°/);
    assert.deepEqual([...D.controls({ ...list[1], settings: { vrr: 0, cm: "srgb", bitdepth: 8 } }).find(r => r.title === "Rotation").options.map(o => o.label)], ["Normal", "90°", "180°", "270°"]);
    assert.equal(D.controls(list[3]).length, 0);
});

test("overridden: one plain line naming the later file, none without one", () => {
    const o = { name: "custom.lua", path: "~/.config/hypr/custom.lua", line: 270 };
    assert.equal(D.overridden(m("A", 0, { overridden_by: o })), "custom.lua sets this monitor too and wins at the next reload (~/.config/hypr/custom.lua, line 270).");
    assert.equal(D.overridden(m("A", 0, { overridden_by: null })), "");
    assert.match(D.overridden(m("A", 0, { overridden_by: { ...o, maybe: true } })), /^custom\.lua sets this monitor now, under a condition of its own, .*line 270\)\.$/);
    assert.notEqual(D.signature([m("A", 0, { overridden_by: o })]), D.signature([m("A", 0)]), "the page redraws when the file changes");
});

test("profileRows: their own first as Standard, Laptop only built in, named ones removable", () => {
    const rows = D.profileRows({ in_use: "Laptop only", choices: [{ name: "", stored: true }, { name: "Laptop only", stored: false }, { name: "Talk", stored: true }] });
    assert.deepEqual(rows.map(r => [r.label, r.inUse, r.removable]), [["Standard", false, false], ["Laptop only", true, false], ["Talk", false, true]]);
    assert.match(rows[0].subtitle, /whenever this set of monitors is connected/);
    assert.match(D.profileRows({ in_use: "", choices: [{ name: "", stored: false }] })[0].subtitle, /Not saved yet/);
    assert.equal(D.profileRows(null).length, 0);
});

// ---- arranging by dragging ----
const A = {};
vm.runInNewContext(readFileSync(new URL("../../parts/displays/displays.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "") + "\nthis.A = { rects, problem, snap, step, changed, layoutValue, fit };", A);
const R = A.A;
const two = () => R.rects([m("A", 0, { id_description: "a" }), m("B", 2560, { id_description: "b" })]);
const at = (rs, id) => { const r = rs.find(x => x.id === id); return [r.x, r.y]; };

test("arrange: a gap or a cover cannot be saved", () => {
    const rs = two();
    assert.equal(R.problem(rs), "");
    assert.match(R.problem(rs.map(r => r.id === "b" ? { ...r, x: 3000 } : r)), /stand apart/);
    assert.match(R.problem(rs.map(r => r.id === "b" ? { ...r, x: 1000 } : r)), /cover each other/);
});

test("arrange: a drop snaps to the nearest edge; B dropped left of A swaps them", () => {
    const rs = two();
    assert.deepEqual(at(R.snap(rs, "b", -2400, 50, 0), "b"), [-2560, 50]);
    assert.deepEqual(at(R.snap(rs, "b", -2400, 50, 100), "b"), [-2560, 0], "pulled in line with A's top");
    assert.deepEqual(at(R.snap(rs, "b", 1200, 1500, 0), "b"), [1200, 1440], "below A, where it was dropped along the edge");
    const swapped = R.snap(rs, "b", -2560, 0, 0);
    assert.equal(R.problem(swapped), "");
    assert.equal(R.changed(swapped, [m("A", 0, { id_description: "a" }), m("B", 2560, { id_description: "b" })]), true);
    assert.equal(R.changed(rs, [m("A", 0, { id_description: "a" }), m("B", 2560, { id_description: "b" })]), false);
    assert.deepEqual(JSON.parse(R.layoutValue(swapped)), { a: [0, 0], b: [-2560, 0] });
});

test("arrange: the arrow keys go to the next fine place that way", () => {
    const rs = two();
    assert.deepEqual(at(R.step(rs, "b", "left"), "b"), [-2560, 0]);
    const below = R.step(rs, "b", "down");
    assert.equal(R.problem(below), "");
    assert.ok(at(below, "b")[1] > 0);
    assert.deepEqual(at(R.step(rs, "b", "right"), "b"), [2560, 0], "nothing further right: it stays");
});
