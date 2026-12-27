// Unit tests for kit/qs/hypr.js, what HyprQuery asks Hyprland's socket and how it reads the answer. Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const ctx = {};
vm.runInNewContext(readFileSync(new URL("../../kit/qs/hypr.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "") + "\nthis.H = { socketPath, request, union, parse, pick, monitorAt, isRealWindow, focusedName, fullscreenMonitors, overlaps, floatingOn, coveredMonitors };", ctx);
const H = ctx.H;

test("request: j/ for one, a batch for several", () => {
    assert.equal(H.request(["monitors"]), "j/monitors");
    assert.equal(H.request(["monitors all"]), "j/monitors all");
    assert.equal(H.request(["monitors", "clients"]), "[[BATCH]]j/monitors;j/clients");
    assert.equal(H.socketPath("/run/user/1000", "abc"), "/run/user/1000/hypr/abc/.socket.sock");
});

test("union: every request once, in the order first asked", () => {
    assert.deepEqual([...H.union([["monitors"], ["workspaces", "monitors"], ["clients"], undefined])], ["monitors", "workspaces", "clients"]);
});

// What Hyprland 0.56 writes for [[BATCH]]j/cursorpos;j/activeworkspace (as read):
// each answer, then three newlines; some answers start or end with a newline of their own.
const batch = '\n{\n    "x": 2861,\n    "y": 454\n}\n\n\n\n{\n    "id": 124,\n    "name": "124"\n}';

test("parse: a batch by name, each with its raw text", () => {
    const r = H.parse(["cursorpos", "activeworkspace"], batch);
    assert.equal(r.cursorpos.x, 2861);
    assert.equal(r.activeworkspace.id, 124);
    assert.equal(r.raw.activeworkspace, '{\n    "id": 124,\n    "name": "124"\n}');
    assert.equal(H.parse(["monitors"], '[{"id":0}]\n').raw.monitors, '[{"id":0}]');
});

test("parse: null until the answer is whole (it can come in pieces)", () => {
    for (let i = 0; i < batch.length; i++)
        assert.equal(H.parse(["cursorpos", "activeworkspace"], batch.slice(0, i)), null, `cut at ${i}`);
    assert.notEqual(H.parse(["cursorpos", "activeworkspace"], batch), null);
});

test("parse: null on missing parts, extra parts, unknown requests or broken JSON", () => {
    assert.equal(H.parse(["monitors", "clients"], "[]"), null);
    assert.equal(H.parse(["monitors", "clients"], "[]\n\n\n[]\n\n\n[]"), null);
    assert.equal(H.parse(["monitors", "nonsense"], "[]\n\n\nunknown request"), null);
    assert.equal(H.parse(["monitors"], "unknown request"), null);
    assert.equal(H.parse(["monitors"], "{not json"), null);
    assert.equal(H.parse(["monitors"], ""), null);
});

test("pick: one query's part of a batch", () => {
    const r = H.pick(H.parse(["cursorpos", "activeworkspace"], batch), ["activeworkspace"]);
    assert.equal(r.activeworkspace.id, 124);
    assert.equal(r.cursorpos, undefined);
    assert.deepEqual(Object.keys(r.raw), ["activeworkspace"]);
});

test("monitorAt: the monitor under the pointer, scaled and rotated; null without one", () => {
    const monitors = [
        { name: "DP-1", x: 0, y: 0, width: 2560, height: 1440, scale: 1, transform: 0 },
        { name: "DP-2", x: 2560, y: 0, width: 3840, height: 2160, scale: 1.5, transform: 0 },
        { name: "HDMI-A-1", x: 5120, y: 0, width: 1920, height: 1080, scale: 1, transform: 1 },
    ];
    assert.equal(H.monitorAt({ cursorpos: { x: 10, y: 10 }, monitors }), "DP-1");
    assert.equal(H.monitorAt({ cursorpos: { x: 5119, y: 1439 }, monitors }), "DP-2");
    assert.equal(H.monitorAt({ cursorpos: { x: 5200, y: 1900 }, monitors }), "HDMI-A-1");
    assert.equal(H.monitorAt({ cursorpos: { x: 5200, y: 2000 }, monitors }), null);
    assert.equal(H.monitorAt(null), null);
    assert.equal(H.monitorAt({ monitors }), null);
});

test("isRealWindow: mapped, visible, on a real workspace, not tagged drift-skip", () => {
    const w = (extra = {}) => ({ mapped: true, hidden: false, title: "x", workspace: { id: 3 }, ...extra });
    assert.equal(H.isRealWindow(w()), true);
    assert.equal(H.isRealWindow(w({ mapped: false })), false);
    assert.equal(H.isRealWindow(w({ hidden: true })), false);
    assert.equal(H.isRealWindow(w({ workspace: { id: -98 } })), false);
    assert.equal(H.isRealWindow(w({ tags: ["drift-skip*"] })), false);
    assert.equal(H.isRealWindow(w({ tags: ["drift-skip"] })), false);
    assert.equal(H.isRealWindow(w({ tags: ["drift-skipper*"] })), true);
});

test("focusedName: Hyprland's focused monitor from the list, else null", () => {
    assert.equal(H.focusedName([{ name: "DP-4" }, { name: "DP-9", focused: true }]), "DP-9");
    assert.equal(H.focusedName([{ name: "DP-4", focused: false }]), null);
    assert.equal(H.focusedName([]), null);
    assert.equal(H.focusedName(null), null);
});

test("fullscreenMonitors: a monitor whose shown workspace has a fullscreen window", () => {
    const monitors = [{ name: "L", activeWorkspace: { id: 1 }, specialWorkspace: { id: 0 } }, { name: "C", activeWorkspace: { id: 2 }, specialWorkspace: { id: -98 } }, { name: "R", activeWorkspace: { id: 3 } }];
    const clients = [
        { workspace: { id: 1 }, fullscreen: 2 },
        { workspace: { id: 2 }, fullscreen: 1 },
        { workspace: { id: -98 }, fullscreen: 3 },
        { workspace: { id: 4 }, fullscreen: 2 },
    ];
    assert.deepEqual([...H.fullscreenMonitors(monitors, clients)], ["L", "C"]);
    assert.deepEqual([...H.fullscreenMonitors(monitors, [{ workspace: { id: 3 }, fullscreen: 1 }])], []);
    assert.deepEqual([...H.fullscreenMonitors(null, null)], []);
});

// Whoever judges by window geometry (the dock's and the bar's Smart) polls only while a
// floating window is on a workspace it looks at.
test("floatingOn: a floating window on one of the workspaces", () => {
    const tiled = { floating: false, workspace: { id: 3 } };
    const floating = { floating: true, workspace: { id: 3 } };
    assert.equal(H.floatingOn([tiled], [3]), false, "tiled windows raise events when they change");
    assert.equal(H.floatingOn([], [3]), false, "an empty workspace never polls");
    assert.equal(H.floatingOn([tiled, floating], [3]), true);
    assert.equal(H.floatingOn([floating], [4]), false, "a floating window on another workspace");
    assert.equal(H.floatingOn([floating], [4, 3]), true, "any of the workspaces");
    assert.equal(H.floatingOn([{ ...floating, hidden: true }], [3]), false, "a hidden group member");
    assert.equal(H.floatingOn([null, undefined], [3]), false, "windows not read yet");
    assert.equal(H.floatingOn(null, [3]), false);
});

test("overlaps: a window's rectangle against a zone", () => {
    const w = { at: [100, 100], size: [200, 100] };
    assert.equal(H.overlaps(w, 0, 0, 1000, 101), true);
    assert.equal(H.overlaps(w, 0, 0, 1000, 100), false, "touching the edge is not reaching in");
    assert.equal(H.overlaps(w, 300, 0, 100, 1000), false);
    assert.equal(H.overlaps({ ...w, hidden: true }, 0, 0, 1000, 1000), false);
    assert.equal(H.overlaps({ at: [0, 0] }, 0, 0, 10, 10), false, "no geometry read yet");
    assert.equal(H.overlaps(null, 0, 0, 10, 10), false);
});

// The bar's "Smart" hiding. Monitor DP-1 at 2560,0 (1440 px high); the bar's strip 56 px,
// the windows' gap to the edge 10 px.
const strip = 56;
const gaps = 10;
const mon = (reserved, ws = 1) => ({ name: "DP-1", x: 2560, y: 0, width: 2560, height: 1440, scale: 1, transform: 0, activeWorkspace: { id: ws }, specialWorkspace: { id: 0 }, reserved: [0, reserved, 0, 0] });
// A tiled or maximised window as Hyprland lays it out: from the top of the room left to windows.
const tiledAt = (reserved, extra = {}) => ({ workspace: { id: 1 }, floating: false, at: [2560 + gaps, reserved + gaps], size: [2560 - 2 * gaps, 1440 - reserved - 2 * gaps], ...extra });

test("coveredMonitors: an empty workspace leaves the bar shown, a window in its strip hides it", () => {
    assert.deepEqual([...H.coveredMonitors([mon(0)], [], strip)], []);
    assert.deepEqual([...H.coveredMonitors([mon(0)], [tiledAt(0)], strip)], ["DP-1"]);
    assert.deepEqual([...H.coveredMonitors([mon(0)], [tiledAt(0, { fullscreen: 1 })], strip)], ["DP-1"], "maximised");
    assert.deepEqual([...H.coveredMonitors([mon(0, 2)], [tiledAt(0)], strip)], [], "the window is on another workspace");
    const lower = { workspace: { id: 1 }, floating: false, at: [2560 + gaps, 720], size: [2560 - 2 * gaps, 710] };
    assert.deepEqual([...H.coveredMonitors([mon(0)], [lower], strip)], [], "the lower tile of a split");
    assert.deepEqual([...H.coveredMonitors(null, null, strip)], []);
});

test("coveredMonitors: a floating window counts where it stands", () => {
    const high = { workspace: { id: 1 }, floating: true, at: [3000, 20], size: [800, 600] };
    const low = { ...high, at: [3000, 300] };
    assert.deepEqual([...H.coveredMonitors([mon(0)], [high], strip)], ["DP-1"]);
    assert.deepEqual([...H.coveredMonitors([mon(0)], [low], strip)], []);
    assert.deepEqual([...H.coveredMonitors([mon(strip)], [low], strip)], [], "the bar's reservation does not move it");
    assert.deepEqual([...H.coveredMonitors([mon(strip)], [high], strip)], ["DP-1"]);
    assert.deepEqual([...H.coveredMonitors([mon(0)], [{ ...high, at: [100, 20] }], strip)], [], "on another monitor's part of the layout");
});

test("coveredMonitors: a window on a special workspace opened over the monitor counts", () => {
    const m = { ...mon(0), specialWorkspace: { id: -98 } };
    assert.deepEqual([...H.coveredMonitors([m], [tiledAt(0, { workspace: { id: -98 } })], strip)], ["DP-1"]);
});

// The loop of "Smart" with "Make room": the bar hides while a window reaches into its strip, gives
// the strip back, the window grows into it; shown, it takes the strip and the window shrinks below
// it. Judged where the window stands, each answer would undo itself. Judged without the reservation,
// both layouts give the same answer, so the bar settles after one step.
test("coveredMonitors: the bar's own reservation never flips the answer (Smart with Make room)", () => {
    for (const start of [true, false]) {
        let shown = start;
        const seen = [];
        for (let i = 0; i < 6; i++) {
            const reserved = shown ? strip - 1 : 0;
            const covered = H.coveredMonitors([mon(reserved)], [tiledAt(reserved)], strip).length > 0;
            shown = !covered;
            seen.push(shown);
        }
        assert.deepEqual(seen, [false, false, false, false, false, false], `starting ${start ? "shown" : "hidden"}`);
    }
    for (const start of [true, false]) {
        let shown = start;
        for (let i = 0; i < 6; i++) {
            const reserved = shown ? strip - 1 : 0;
            shown = H.coveredMonitors([mon(reserved)], [], strip).length === 0;
            assert.equal(shown, true, "an empty workspace keeps it shown");
        }
    }
});
