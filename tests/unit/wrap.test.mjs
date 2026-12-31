import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const src = readFileSync(new URL("../../parts/input/wrap.js", import.meta.url), "utf8").replace(/^\.pragma library$/m, "");
const W = new Function(src + "; return { hasEdge, target };")();

const s = (name, x, y, width, height) => ({ name, x, y, width, height });
const THREE = [s("A", 0, 0, 2560, 1440), s("C", 5120, 0, 2560, 1440), s("B", 2560, 0, 2560, 1440)];

test("only the outer edges wrap", () => {
    const edges = THREE.flatMap(m => ["left", "right"].filter(side => W.hasEdge(THREE, m.name, side)).map(side => m.name + side));
    assert.deepEqual(edges, ["Aleft", "Cright"]);
});

test("one monitor, or monitors above each other, wrap nowhere", () => {
    for (const l of [[THREE[0]], [s("A", 0, 0, 1920, 1080), s("B", 0, 1080, 1920, 1080)], [s("A", 0, 0, 2560, 1440), s("B", 300, 1440, 1920, 1080)]])
        for (const m of l)
            assert.ok(!W.hasEdge(l, m.name, "left") && !W.hasEdge(l, m.name, "right"));
});

test("the pointer comes back at the same height, clear of the other strip", () => {
    assert.deepEqual(W.target(THREE, "left", 700), { x: 7676, y: 700 });
    assert.deepEqual(W.target(THREE, "right", 700), { x: 3, y: 700 });
});

test("a smaller monitor takes the nearest height, stacked ones the nearest monitor", () => {
    const l = [s("A", 0, 0, 2560, 1440), s("B", 2560, 200, 1920, 500), s("C", 2560, 700, 1920, 500)];
    assert.equal(W.target(l, "left", 10).y, 200);
    assert.equal(W.target(l, "left", 900).y, 900);
    assert.equal(W.target(l, "left", 1400).y, 1199);
});
