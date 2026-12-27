// Unit tests for kit/qs/bar-geometry.js (the bar's size and outer gap, read by the bar and the
// notification popups). Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const src = f => readFileSync(new URL("../../kit/qs/" + f, import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "");
const ctx = {};
vm.runInNewContext(src("monitors.js") + "\nthis.Mon = { MODES, mode, showOn };", ctx);
vm.runInNewContext(src("bar-geometry.js").replace(/^\.import .*$/m, "") + "\nthis.X = { SIZES, EDGE, size, outerGap, popoutTop, barOn, topOn };", ctx);
const G = ctx.X;

const left = { name: "DP-1", description: "Zenit Communications Inc ZEN PZ270Q EXMPLE000002", model: "ZEN PZ270Q", x: 0, y: 0 };
const right = { name: "DP-2", description: "DLT D27QC 0x00001234", model: "D27QC", x: 2560, y: 0 };

test("size: the strip per size, Normal for anything unknown", () => {
    assert.deepEqual([G.size("small").thickness, G.size("normal").thickness, G.size("large").thickness], [38, 44, 52]);
    assert.equal(G.size("huge"), G.SIZES.normal);
    assert.equal(G.size(undefined), G.SIZES.normal);
});

test("outerGap: drift · Windows' gapsOut, 12 when unset, within 0-200", () => {
    assert.equal(G.outerGap({ gapsOut: 20 }), 20);
    assert.equal(G.outerGap({ gapsOut: "0" }), 0);
    assert.equal(G.outerGap({ gapsOut: "" }), 12);
    assert.equal(G.outerGap({ gapsOut: "x" }), 12);
    assert.equal(G.outerGap({}), 12);
    assert.equal(G.outerGap(null), 12);
    assert.equal(G.outerGap({ gapsOut: 500 }), 200);
    assert.equal(G.outerGap({ gapsOut: -3 }), 0);
});

test("popoutTop: edge, strip and outer gap, one pixel into the exclusive zone", () => {
    assert.equal(G.popoutTop("normal", 12), 67);
    assert.equal(G.popoutTop("small", 12), 61);
    assert.equal(G.popoutTop("large", 12), 75);
    assert.equal(G.popoutTop("large", 0), 63);
});

test("barOn: as the bar's Outputs picks its screens", () => {
    // Hyprland's list not read yet: "all" is everywhere, a list nowhere.
    assert.equal(G.barOn("all", null, "", "DP-1"), true);
    assert.equal(G.barOn(["D27QC"], null, "", "DP-2"), false);
    // A list that cannot be read: everywhere.
    assert.equal(G.barOn(["D27QC"], [], "", "DP-1"), true);
    assert.equal(G.barOn("all", [left, right], "DP-1", "DP-2"), true);
    assert.equal(G.barOn(["D27QC"], [left, right], "DP-1", "DP-2"), true);
    assert.equal(G.barOn(["D27QC"], [left, right], "DP-1", "DP-1"), false);
});

test("topOn: under the bar where it stands, else the outer gap", () => {
    assert.equal(G.topOn(true, "large", 20), 83);
    assert.equal(G.topOn(false, "large", 20), 20);
});
