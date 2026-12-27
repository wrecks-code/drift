import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

// The geometry and the keys of Settings → Bar → Layout (parts/bar/chips.js).
const C = new Function(readFileSync(new URL("../../parts/bar/chips.js", import.meta.url), "utf8").replace(/^\.pragma library$/m, "")
    + "; return { rekey, freshKey, ids, find, put, stepped, flow, indexAt, lineStep, idOf };")();
const layout = (left, center, right) => ({ left, center, right });
const m = { chip: 36, gap: 4, lineGap: 4 };

test("a widget's key is its id; each mark has its own, and keeps it through an edit from outside", () => {
    const a = C.rekey(null, layout(["title"], ["separator", "time", "separator"], ["spacer", "tray"]));
    assert.deepEqual(C.ids(a), layout(["title"], ["separator", "time", "separator"], ["spacer", "tray"]));
    assert.equal(new Set([...a.left, ...a.center, ...a.right]).size, 6);
    // The date added before: the marks behind it are the same chips.
    const b = C.rekey(a, layout(["title"], ["date", "separator", "time", "separator"], ["spacer", "tray"]));
    assert.deepEqual(b.center.slice(1), a.center);
    // A mark moved to another zone by hand is the one that is missing where it was.
    const c = C.rekey(a, layout(["title", "separator"], ["separator", "time"], ["spacer", "tray"]));
    assert.equal(c.center[0], a.center[0]);
    assert.equal(c.left[1], a.center[2]);
    assert.ok(![...a.left, ...a.center, ...a.right].includes(C.freshKey(a, "separator")));
    assert.equal(C.idOf(C.freshKey(a, "spacer")), "spacer");
    assert.equal(C.idOf("separator+"), "separator");
});
test("moving: to a place, off the bar, one step on past a zone's end, not past the bar's", () => {
    const s = layout(["a", "b"], [], ["c"]);
    assert.deepEqual(C.put(s, "a", { zone: "right", index: 1 }), layout(["b"], [], ["c", "a"]));
    assert.deepEqual(C.put(s, "a", null), layout(["b"], [], ["c"]));
    assert.deepEqual(C.stepped(s, { zone: "left", index: 0 }, 1), { zone: "left", index: 1 });
    assert.deepEqual(C.stepped(s, { zone: "left", index: 1 }, 1), { zone: "center", index: 0 });
    assert.deepEqual(C.stepped(s, { zone: "right", index: 0 }, -1), { zone: "center", index: 0 });
    assert.equal(C.stepped(s, { zone: "left", index: 0 }, -1), null);
    assert.equal(C.stepped(s, { zone: "right", index: 0 }, 1), null);
});
test("chips: left, right and centred, lines that wrap, nothing past the room", () => {
    assert.deepEqual(C.flow([100, 50], 400, "left", -1, m).cells.map(c => c.x), [0, 104]);
    assert.deepEqual(C.flow([100, 50], 400, "right", -1, m).cells.map(c => c.x), [246, 350]);
    const wrapped = C.flow([200, 150, 100], 400, "right", -1, m);
    assert.deepEqual(wrapped.cells.map(c => [c.x, c.y]), [[46, 0], [250, 0], [300, 40]]);
    assert.equal(wrapped.height, 76);
    assert.equal(C.flow([], 400, "left", -1, m).height, 36);
    for (const align of ["left", "center", "right"])
        for (const c of C.flow([390, 80, 120, 200, 30], 400, align, -1, { ...m, middle: 180 }).cells)
            assert.ok(c.x >= 0 && c.x + c.w <= 400, align + JSON.stringify(c));
});
test("Time stands on the middle line while both sides fit, whatever is beside it", () => {
    const mid = (w, pin, middle) => { const c = C.flow(w, 900, "center", pin, { ...m, middle }).cells[pin]; return c.x + c.w / 2; };
    assert.equal(mid([150, 80, 60], 1, 430), 430);
    assert.equal(mid([80, 60, 140, 20], 0, 430), 430);
    assert.equal(mid([80], 0, 430), 430);
    // One side needs more than its half: the block is centred instead, inside the room.
    const c = C.flow([300, 300, 80], 900, "center", 2, m).cells;
    assert.ok(c[0].x >= 0 && c[2].x + 80 <= 900);
});
test("where a dragged chip lands: by its middle, on the line it is on", () => {
    const cells = C.flow([200, 150, 100], 400, "left", -1, m).cells;
    assert.equal(C.indexAt(cells, 50, 10, m), 0);
    assert.equal(C.indexAt(cells, 150, 10, m), 1);
    assert.equal(C.indexAt(cells, 390, 10, m), 2);
    assert.equal(C.indexAt(cells, 10, 50, m), 2);
    assert.equal(C.indexAt(cells, 390, 500, m), 3);
    assert.equal(C.indexAt([], 390, 500, m), 0);
});
test("Up and Down go to the nearest chip of the next line", () => {
    const spots = { a: { x: 0, y: 0, w: 100 }, b: { x: 300, y: 0, w: 100 }, c: { x: 280, y: 40, w: 60 }, d: { x: 0, y: 80, w: 50 } };
    assert.equal(C.lineStep(spots, "b", 1), "c");
    assert.equal(C.lineStep(spots, "a", 1), "c");
    assert.equal(C.lineStep(spots, "d", -1), "c");
    assert.equal(C.lineStep(spots, "a", -1), "");
});
