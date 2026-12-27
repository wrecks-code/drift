// Unit tests for surfaces/desktop/desktop.js: whether a right click hit the empty desktop, and where
// the menu goes. Monitors and layers modelled on a desk with three: DP-4 at 0, DP-6 at 2560, DP-5 at
// 5120, 2560×1440 each; awww on Background, the bar and the dock's trigger on Top.
// Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const lib = path => readFileSync(new URL(path, import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "").replace(/^\.import .*$/gm, "");
const hctx = {};
vm.runInNewContext(lib("../../kit/qs/hypr.js") + "\nthis.H = { monitorAt, shownWorkspaces, overlaps };", hctx);
const ctx = { Hypr: hctx.H };
vm.runInNewContext(lib("../../surfaces/desktop/desktop.js") + "\nthis.D = { emptyAt, place };", ctx);
const { emptyAt, place } = ctx.D;
const plain = v => JSON.parse(JSON.stringify(v));

const mon = (id, name, x, ws, special = 0) => ({ id, name, x, y: 0, width: 2560, height: 1440, scale: 1, transform: 0, activeWorkspace: { id: ws }, specialWorkspace: { id: special } });
const win = (monitor, ws, at, size, extra = {}) => ({ monitor, workspace: { id: ws }, at, size, mapped: true, hidden: false, fullscreen: 0, pinned: false, ...extra });
const layer = (namespace, x, y, w, h) => ({ namespace, x, y, w, h });
const layersOf = (x, extra = {}) => ({
    levels: {
        "0": [layer("awww-daemon", x, 0, 2560, 1440)],
        "1": [],
        "2": [layer("drift-bar", x, 0, 2560, 56), layer("drift-dock-trigger", x + 704, 1420, 1152, 20), ...(extra.top ?? [])],
        "3": extra.overlay ?? []
    }
});
function state(cursor, { clients = [], centreWs = 30, special = 0, top = [], overlay = [] } = {}) {
    return {
        cursorpos: { x: cursor[0], y: cursor[1] },
        monitors: [mon(0, "DP-4", 0, 10), mon(1, "DP-5", 5120, 50), mon(2, "DP-6", 2560, centreWs, special)],
        clients,
        layers: { "DP-4": layersOf(0), "DP-5": layersOf(5120), "DP-6": layersOf(2560, { top, overlay }) }
    };
}

test("an empty workspace: the menu opens at the pointer, on that monitor", () => {
    assert.deepEqual(plain(emptyAt(state([3000, 700]))), { monitor: "DP-6", x: 440, y: 700 });
});

test("a window under the pointer, or the bar or the dock's edge: no menu", () => {
    const tiled = [win(2, 30, [2572, 67], [2536, 1361])];
    assert.equal(emptyAt(state([3000, 700], { clients: tiled })), null);
    assert.equal(emptyAt(state([3000, 20])), null, "the bar");
    assert.equal(emptyAt(state([3500, 1430])), null, "the dock's trigger");
});

test("the gap around a window is the desktop; a window on another workspace or monitor is not in the way", () => {
    const tiled = [win(2, 30, [2572, 67], [2536, 1361])];
    assert.equal(emptyAt(state([2565, 700], { clients: tiled })).monitor, "DP-6");
    const elsewhere = [win(2, 31, [2572, 67], [2536, 1361]), win(0, 10, [12, 67], [2536, 1361])];
    assert.equal(emptyAt(state([3000, 700], { clients: elsewhere })).monitor, "DP-6");
});

test("a fullscreen window on the monitor: never a menu, wherever the pointer is", () => {
    const game = [win(2, 30, [2560, 0], [800, 600], { fullscreen: 2 })];
    assert.equal(emptyAt(state([4000, 1000], { clients: game })), null);
});

test("a special workspace shown over it, a pinned window, a hidden one", () => {
    const scratch = [win(2, -98, [2700, 200], [1000, 800])];
    assert.equal(emptyAt(state([3000, 700], { clients: scratch, special: -98 })), null);
    assert.equal(emptyAt(state([3000, 700], { clients: scratch })).monitor, "DP-6", "the special workspace is not shown");
    const pinned = [win(2, 31, [2700, 200], [1000, 800], { pinned: true })];
    assert.equal(emptyAt(state([3000, 700], { clients: pinned })), null);
    const hidden = [win(2, 30, [2572, 67], [2536, 1361], { hidden: true })];
    assert.equal(emptyAt(state([3000, 700], { clients: hidden })).monitor, "DP-6");
});

test("Landing (the launcher on Top) and the menu itself are see-through; the search, the overview are not", () => {
    const landing = layer("drift-launcher", 2560, 0, 2560, 1440);
    assert.equal(emptyAt(state([3000, 700], { top: [landing] })).monitor, "DP-6");
    assert.equal(emptyAt(state([3000, 700], { overlay: [layer("drift-desktop", 2560, 0, 2560, 1440)] })).monitor, "DP-6");
    assert.equal(emptyAt(state([3000, 700], { overlay: [landing] })), null, "the search");
    assert.equal(emptyAt(state([3000, 700], { overlay: [layer("drift-overview", 2560, 0, 2560, 1440)] })), null);
});

test("no readable answer: no menu", () => {
    assert.equal(emptyAt(null), null);
    assert.equal(emptyAt({ cursorpos: { x: 99999, y: 0 }, monitors: [mon(0, "DP-4", 0, 10)], clients: [], layers: {} }), null);
});

test("the panel's corner sits at the pointer, and turns away from an edge", () => {
    assert.deepEqual(plain(place(100, 100, 240, 400, 2560, 1440, 8)), { x: 100, y: 100, origin: "topLeft" });
    assert.deepEqual(plain(place(2500, 100, 240, 400, 2560, 1440, 8)), { x: 2260, y: 100, origin: "topRight" });
    assert.deepEqual(plain(place(100, 1300, 240, 400, 2560, 1440, 8)), { x: 100, y: 900, origin: "bottomLeft" });
    assert.deepEqual(plain(place(2500, 1300, 240, 400, 2560, 1440, 8)), { x: 2260, y: 900, origin: "bottomRight" });
});
