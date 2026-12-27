// Unit tests for surfaces/launcher/landing.js: when Landing comes up, on which screen, and which
// windows of the other screens it lists in what order. Three monitors:
// left DP-4 (base 10, a chat on 9), centre DP-6 (base 30), right DP-5 (base 50).
// Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const lib = path => readFileSync(new URL(path, import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "").replace(/^\.import .*$/gm, "");
const hctx = {};
vm.runInNewContext(lib("../../kit/qs/hypr.js") + "\nthis.H = { parse, isRealWindow, monitorAt };", hctx);
const ctx = { Hypr: hctx.H };
vm.runInNewContext(lib("../../surfaces/launcher/landing.js") + "\nthis.L = { readState, isEmptyOn, snapshot, trigger, sides, shownWs, isBlank, remember, refill, decide, switchCommand, overlayOpen, dragging, pointerEnter, pointerLeaveCloses, stillDismissed, dismissedBy, arrival, dismissedNow };", ctx);
const { arrival, dismissedNow, overlayOpen, dragging, pointerEnter, pointerLeaveCloses, stillDismissed, dismissedBy, isEmptyOn, snapshot, trigger, sides, shownWs, isBlank, remember, refill, decide, switchCommand } = ctx.L;
// As the launcher gets it: Hyprland's batch answer through HyprQuery's parse.
const readState = t => ctx.L.readState(hctx.H.parse(["monitors", "clients"], t));

const mon = (id, name, x, ws, extra = {}) => ({ id, name, x, y: 0, width: 2560, height: 1440, scale: 1, activeWorkspace: { id: ws }, specialWorkspace: { id: 0 }, focused: false, ...extra });
const win = (addr, monitor, ws, at = [0, 0], extra = {}) => ({ address: addr, monitor, workspace: { id: ws }, at, size: [2536, 1361], focusHistoryID: 5, mapped: true, hidden: false, ...extra });
// Arrays from the vm context have its own prototype: copy them into this realm before comparing.
const ids = l => Array.from(l, c => c.address);
const text = (mons, clients) => JSON.stringify(mons) + "\n\n\n" + JSON.stringify(clients);

// Centre on 30 or 31; left shows an editor (10), a chat hidden on 9; right shows a video (50).
function layout(centreWs = 31, centreWindows = []) {
    const mons = [mon(0, "DP-4", 0, 10), mon(1, "DP-5", 5120, 50), mon(2, "DP-6", 2560, centreWs, { focused: true })];
    const clients = [
        win("0xeditor", 0, 10, [12, 67], { focusHistoryID: 1 }),
        win("0xchat", 0, 9, [12, 67], { focusHistoryID: 3 }),
        win("0xvideo", 1, 50, [5132, 67], { focusHistoryID: 2 }),
        win("0xtray", 0, -98, [0, 0]),
        ...centreWindows
    ];
    return readState(text(mons, clients));
}

test("readState keeps real windows only and refuses broken text", () => {
    const st = layout();
    assert.equal(st.mons.length, 3);
    assert.deepEqual(ids(st.clients), ["0xeditor", "0xchat", "0xvideo"]);
    const hidden = readState(text([mon(0, "DP-4", 0, 10)], [win("0xa", 0, 10, [0, 0], { hidden: true }), win("0xb", 0, 10, [0, 0], { mapped: false })]));
    assert.equal(hidden.clients.length, 0);
    assert.equal(readState(""), null);
    assert.equal(readState("{not json"), null);
    assert.equal(readState('{"a":1}\n\n\n[]'), null);
    assert.equal(readState("[]"), null);
});

test("isEmptyOn: no windows on the shown workspace; special workspaces and bad ids never count", () => {
    const st = layout(31);
    const by = n => st.mons.find(m => m.name === n);
    assert.equal(isEmptyOn(st, by("DP-6")), true);
    assert.equal(isEmptyOn(st, by("DP-4")), false);
    assert.equal(isEmptyOn(st, mon(2, "DP-6", 2560, 31, { specialWorkspace: { id: -98 } })), false);
    assert.equal(isEmptyOn(st, mon(2, "DP-6", 2560, 0)), false);
    assert.equal(isEmptyOn(st, mon(2, "DP-6", 2560, -98)), false);
});

test("trigger: nothing on the very first look (no earlier state to compare)", () => {
    const st = layout(31);
    assert.equal(trigger(null, snapshot(st), st.mons, "", false, false), null);
});

test("trigger: switching a screen to an empty workspace brings Landing there, not to the focused one", () => {
    const before = snapshot(layout(30, [win("0xbrowser", 2, 30)]));
    const st = layout(31);
    st.mons.forEach(m => m.focused = m.name === "DP-4"); // pointer moved focus to the left within the dwell
    assert.equal(trigger(before, snapshot(st), st.mons, "", false, false)?.name, "DP-6");
});

test("trigger: switching to a workspace with windows, or focus moving between screens, does nothing", () => {
    const before = snapshot(layout(31));
    const full = layout(30, [win("0xbrowser", 2, 30)]);
    assert.equal(trigger(before, snapshot(full), full.mons, "", false, false), null);
    const same = layout(31);
    same.mons.forEach(m => m.focused = m.name === "DP-5");
    assert.equal(trigger(before, snapshot(same), same.mons, "", false, false), null);
});

test("trigger: the last window dragged off a shown workspace brings Landing (a chat back to the left)", () => {
    const before = snapshot(layout(31, [win("0xchat2", 2, 31)]));
    const st = layout(31);
    assert.equal(trigger(before, snapshot(st), st.mons, "move", false, false)?.name, "DP-6");
});

test("trigger: closing the last window only with \"Also after closing\"", () => {
    const before = snapshot(layout(31, [win("0xgame", 2, 31)]));
    const st = layout(31);
    assert.equal(trigger(before, snapshot(st), st.mons, "close", true, false), null);
    assert.equal(trigger(before, snapshot(st), st.mons, "close", true, true)?.name, "DP-6");
});

test("trigger: a switch right after a close (custom.lua sends you to the base workspace) only with the setting", () => {
    const before = snapshot(layout(31, [win("0xgame", 2, 31)]));
    const st = layout(30);
    assert.equal(trigger(before, snapshot(st), st.mons, "close", true, false), null);
    assert.equal(trigger(before, snapshot(st), st.mons, "close", true, true)?.name, "DP-6");
});

test("trigger: a workspace that stayed empty does not fire again", () => {
    const st = layout(31);
    assert.equal(trigger(snapshot(st), snapshot(st), st.mons, "move", false, true), null);
});

test("trigger: a monitor that appeared since the last look is not a switch", () => {
    const st = layout(31);
    const before = snapshot(st);
    delete before["DP-6"];
    assert.equal(trigger(before, snapshot(st), st.mons, "", false, false), null);
});

test("sides: left screen's windows on the left, right screen's on the right, own screen never", () => {
    const st = layout(31, [win("0xown", 2, 33)]);
    const s = sides(st, st.mons.find(m => m.name === "DP-6"), "all", "workspace", 4);
    assert.deepEqual(ids(s.left), ["0xchat", "0xeditor"]);
    assert.deepEqual(ids(s.right), ["0xvideo"]);
});

test("sides: workspace order = the stack (9 above 10), gap marker at each new workspace", () => {
    const st = layout(31, [win("0xeditor2", 0, 10, [1300, 67]), win("0xfiles", 0, 11, [12, 67])]);
    const s = sides(st, st.mons.find(m => m.name === "DP-6"), "all", "workspace", 8);
    assert.deepEqual(ids(s.left), ["0xchat", "0xeditor", "0xeditor2", "0xfiles"]);
    assert.deepEqual(Array.from(s.left, c => c.wsBreak), [false, true, false, true]);
});

test("sides: recently used order and no gap markers", () => {
    const st = layout(31);
    const s = sides(st, st.mons.find(m => m.name === "DP-6"), "all", "recent", 4);
    assert.deepEqual(ids(s.left), ["0xeditor", "0xchat"]);
    assert.ok(s.left.every(c => c.wsBreak === false));
});

test("sides: \"On screen now\" leaves out hidden workspaces, \"Off\" lists nothing, count caps each screen", () => {
    const st = layout(31);
    const centre = st.mons.find(m => m.name === "DP-6");
    assert.deepEqual(ids(sides(st, centre, "visible", "workspace", 4).left), ["0xeditor"]);
    const off = sides(st, centre, "off", "workspace", 4);
    assert.equal(off.left.length + off.right.length, 0);
    assert.deepEqual(ids(sides(st, centre, "all", "workspace", 1).left), ["0xchat"]);
    assert.equal(sides(st, centre, "all", "workspace", 0).left.length, 0);
});

test("sides: Landing on the left screen lists both other screens on the right, the nearer one first", () => {
    const st = layout(31, [win("0xbrowser", 2, 31)]);
    const s = sides(st, st.mons.find(m => m.name === "DP-4"), "all", "workspace", 8);
    assert.equal(s.left.length, 0);
    assert.deepEqual(ids(s.right), ["0xbrowser", "0xvideo"]);
    assert.deepEqual(Array.from(s.right, c => c.col), [0, 1]);
    assert.deepEqual(Array.from(s.right, c => c.wsBreak), [false, false]);
});

test("sides: count caps each screen, not the side; recent order keeps screens apart", () => {
    const st = layout(31, [win("0xbrowser", 2, 31, [0, 0], { focusHistoryID: 4 }), win("0xbrowser2", 2, 32, [0, 0], { focusHistoryID: 6 })]);
    const s = sides(st, st.mons.find(m => m.name === "DP-4"), "all", "recent", 1);
    assert.deepEqual(ids(s.right), ["0xbrowser", "0xvideo"]);
    assert.deepEqual(Array.from(s.right, c => c.col), [0, 1]);
    assert.ok(sides(st, st.mons.find(m => m.name === "DP-6"), "all", "workspace", 8).left.every(c => c.col === 0));
});

test("sides: onShown marks the windows on the workspace their screen shows now", () => {
    const st = layout(31);
    const s = sides(st, st.mons.find(m => m.name === "DP-6"), "all", "workspace", 8);
    assert.deepEqual(Array.from(s.left, c => [c.address, c.onShown]), [["0xchat", false], ["0xeditor", true]]);
    assert.equal(s.right[0].onShown, true);
    assert.deepEqual({ ...shownWs(st) }, { 0: 10, 1: 50, 2: 31 });
});

test("sides: scaled monitors are split by their logical centre", () => {
    const mons = [mon(0, "L", 0, 1, { width: 3840, height: 2160, scale: 2 }), mon(1, "C", 1920, 2), mon(2, "R", 4480, 3)];
    const st = readState(text(mons, [win("0xl", 0, 1), win("0xr", 2, 3)]));
    const s = sides(st, mons[1], "all", "workspace", 4);
    assert.deepEqual([ids(s.left), ids(s.right)], [["0xl"], ["0xr"]]);
});

test("sides: windows without a position still sort (no crash on a missing `at`)", () => {
    const st = layout(31, [win("0xnoat", 0, 10, undefined)]);
    delete st.clients.find(c => c.address === "0xnoat").at;
    const s = sides(st, st.mons.find(m => m.name === "DP-6"), "all", "workspace", 8);
    assert.equal(s.left.length, 3);
});

test("isBlank: an all-black still is blank, dark UI and a single bright pixel are not, alpha ignored", () => {
    const px = (n, rgba) => Array.from({ length: n }, () => rgba).flat();
    assert.equal(isBlank(px(64, [0, 0, 0, 255])), true);
    assert.equal(isBlank(px(64, [3, 4, 6, 255])), true);
    assert.equal(isBlank(px(64, [0, 0, 0, 0])), true);
    assert.equal(isBlank(px(64, [14, 17, 33, 255])), false); // a dark navy page
    assert.equal(isBlank(px(63, [0, 0, 0, 255]).concat([200, 200, 200, 255])), false);
    assert.equal(isBlank([]), false);
    assert.equal(isBlank(null), false);
    assert.equal(isBlank(new Uint8ClampedArray(256)), true);
});

test("trigger: closing the last window on a transient workspace waits for custom.lua's switch", () => {
    const keep = st => (st.persistent = [9, 10, 30, 50], st);
    const before = snapshot(keep(layout(31, [win("0xterm", 2, 31)])));
    const st = keep(layout(31));
    assert.equal(trigger(before, snapshot(st), st.mons, "close", true, true), null);
    const onBase = snapshot(keep(layout(30, [win("0xterm", 2, 30)])));
    const base = keep(layout(30));
    assert.equal(trigger(onBase, snapshot(base), base.mons, "close", true, true)?.name, "DP-6");
});

// The left screen (DP-4) shows an editor alone on 10, a chat on 9; Landing on the centre pulls
// the editor over. The left screen goes back to its windows instead of showing Landing.
function pulled(leftWindows = [win("0xchat", 0, 9, [12, 67])]) {
    const mons = [mon(0, "DP-4", 0, 10), mon(1, "DP-5", 5120, 50), mon(2, "DP-6", 2560, 31, { focused: true })];
    const clients = [win("0xeditor", 2, 31), win("0xvideo", 1, 50, [5132, 67]), ...leftWindows];
    return readState(text(mons, clients));
}
const beforePull = (leftWindows = [win("0xchat", 0, 9, [12, 67])]) => {
    const mons = [mon(0, "DP-4", 0, 10), mon(1, "DP-5", 5120, 50), mon(2, "DP-6", 2560, 31, { focused: true })];
    return snapshot(readState(text(mons, [win("0xeditor", 0, 10, [12, 67]), win("0xvideo", 1, 50, [5132, 67]), ...leftWindows])));
};
const plain = d => d && { mon: d.mon.name, ws: d.ws };

test("decide: the last window moved off a screen that has other windows switches it there, no Landing", () => {
    const st = pulled();
    assert.deepEqual(plain(decide(beforePull(), snapshot(st), st, "move", false, false, true, { "DP-4": [10, 9] })), { mon: "DP-4", ws: 9 });
});

test("decide: the screen's last shown workspace with windows wins over the nearest one", () => {
    const left = [win("0xchat", 0, 9, [12, 67]), win("0xfiles", 0, 11, [12, 67]), win("0xmail", 0, 14, [12, 67])];
    const st = pulled(left);
    assert.equal(decide(beforePull(left), snapshot(st), st, "move", false, false, true, { "DP-4": [10, 14, 3, 9] }).ws, 14);
});

test("decide: with no history it takes the nearest workspace with windows above, else below", () => {
    const left = [win("0xchat", 0, 9, [12, 67]), win("0xfiles", 0, 12, [12, 67]), win("0xmail", 0, 11, [12, 67])];
    const st = pulled(left);
    assert.equal(decide(beforePull(left), snapshot(st), st, "move", false, false, true, {}).ws, 11);
    const below = [win("0xchat", 0, 9, [12, 67]), win("0xold", 0, 4, [12, 67])];
    const st2 = pulled(below);
    assert.equal(decide(beforePull(below), snapshot(st2), st2, "move", false, false, true, { "DP-4": [10] }).ws, 9);
});

test("decide: a screen with no other workspace with windows gets Landing as before", () => {
    const st = pulled([]);
    assert.deepEqual(plain(decide(beforePull([]), snapshot(st), st, "move", false, false, true, { "DP-4": [10, 9] })), { mon: "DP-4", ws: 0 });
});

test("decide: windows of other screens, special workspaces and the tray never count as the screen's own", () => {
    const left = [win("0xscratch", 0, -99, [12, 67]), win("0xtray", 0, -98, [0, 0])];
    const st = pulled(left);
    assert.equal(decide(beforePull(left), snapshot(st), st, "move", false, false, true, { "DP-4": [10, 31, 50] }).ws, 0);
});

test("decide: setting off keeps Landing on the emptied screen", () => {
    const st = pulled();
    assert.deepEqual(plain(decide(beforePull(), snapshot(st), st, "move", false, false, false, { "DP-4": [10, 9] })), { mon: "DP-4", ws: 0 });
});

test("decide: only a move switches; closing the last window or switching to an empty workspace still means Landing", () => {
    const st = pulled();
    // closed (with "Also after closing"): Landing, not a switch
    assert.deepEqual(plain(decide(beforePull(), snapshot(st), st, "close", true, true, true, { "DP-4": [10, 9] })), { mon: "DP-4", ws: 0 });
    assert.equal(decide(beforePull(), snapshot(st), st, "close", true, false, true, { "DP-4": [10, 9] }), null);
    // the centre scrolled to an empty workspace right after a move elsewhere: Landing there
    const before = snapshot(layout(30, [win("0xbrowser", 2, 30)]));
    const st2 = layout(31);
    assert.deepEqual(plain(decide(before, snapshot(st2), st2, "move", false, false, true, { "DP-6": [31, 30] })), { mon: "DP-6", ws: 0 });
    assert.equal(decide(null, snapshot(st), st, "move", false, false, true, {}), null);
});

test("remember: latest shown workspace first, no repeats, at most 20, gone monitors dropped", () => {
    let r = {};
    for (const ws of [10, 9, 10, 11])
        r = remember(r, { "DP-4": { ws }, "DP-6": { ws: 31 } });
    assert.deepEqual(Array.from(r["DP-4"]), [11, 10, 9]);
    assert.deepEqual(Array.from(r["DP-6"]), [31]);
    for (let ws = 1; ws <= 30; ws++)
        r = remember(r, { "DP-4": { ws } });
    assert.equal(r["DP-4"].length, 20);
    assert.equal(r["DP-4"][0], 30);
    assert.equal(r["DP-6"], undefined);
    assert.deepEqual(Array.from(remember(r, { "DP-4": { ws: 0 } })["DP-4"]).slice(0, 1), [30]);
});

test("refill and switchCommand: the Lua the watcher dispatches", () => {
    const st = pulled();
    assert.equal(refill(st, st.mons.find(m => m.name === "DP-4"), null), 9);
    assert.equal(switchCommand("DP-4", 9, "DP-6"), '(function() hl.dispatch(hl.dsp.focus({ workspace = "9" })); return hl.dsp.focus({ monitor = "DP-6" }) end)()');
    assert.equal(switchCommand("DP-4", 9, "DP-4"), 'hl.dsp.focus({ workspace = "9" })');
    assert.equal(switchCommand("DP-4", 9, ""), 'hl.dsp.focus({ workspace = "9" })');
});

// The pointer moves from the centre (DP-6, x 2560-5119) onto the left screen (DP-4, x 0-2559).
const ctx0 = (extra = {}) => ({ on: true, busy: false, landingOn: "", dismissed: "", ...extra });
const onLeft = { x: 900, y: 500 };
function emptyLeft(extraClients = []) {
    // Left shows the empty 11, the editor stays on the hidden 10 (at the same spot the pointer is).
    const mons = [mon(0, "DP-4", 0, 11), mon(1, "DP-5", 5120, 50), mon(2, "DP-6", 2560, 30, { focused: true })];
    return readState(text(mons, [win("0xeditor", 0, 10, [12, 67]), win("0xbrowser", 2, 30, [2572, 67]), win("0xvideo", 1, 50, [5132, 67]), ...extraClients]));
}
const layersWith = (...ns) => ({ "DP-4": { levels: { 0: [{ namespace: "drift-wallpaper" }], 2: [{ namespace: "drift-bar" }] } }, "DP-6": { levels: { 3: ns.map(n => ({ namespace: n })) } } });

test("pointerEnter: the pointer entering an empty screen and staying brings Landing there", () => {
    const st = emptyLeft();
    assert.equal(pointerEnter(st, "DP-4", onLeft, layersWith(), ctx0())?.name, "DP-4");
    // a window on that screen's hidden workspace under the pointer is not a drag
    assert.equal(dragging(st, st.mons[0], { x: 100, y: 100 }), false);
});

test("pointerEnter: setting off (or Landing off) does nothing", () => {
    assert.equal(pointerEnter(emptyLeft(), "DP-4", onLeft, {}, ctx0({ on: false })), null);
});

test("pointerEnter: not on a screen whose workspace has windows", () => {
    assert.equal(pointerEnter(layout(31), "DP-4", onLeft, {}, ctx0()), null);
});

test("pointerEnter: not when the pointer has already moved on within the dwell", () => {
    assert.equal(pointerEnter(emptyLeft(), "DP-4", { x: 3000, y: 500 }, {}, ctx0()), null);
    assert.equal(pointerEnter(emptyLeft(), "DP-4", null, {}, ctx0()), null);
});

test("pointerEnter: not while a window is being dragged across", () => {
    // A browser from the centre's shown workspace, dragged over the left screen (still on 30)
    const st = emptyLeft([win("0xdragged", 2, 30, [600, 300], { size: [800, 600] })]);
    assert.equal(dragging(st, st.mons[0], onLeft), true);
    assert.equal(pointerEnter(st, "DP-4", onLeft, {}, ctx0()), null);
    // the pointer beside the dragged window: no drag across this point
    assert.equal(pointerEnter(st, "DP-4", { x: 2000, y: 1300 }, {}, ctx0())?.name, "DP-4");
});

test("pointerEnter: not while another overlay is open, the bar and wallpaper never count", () => {
    const st = emptyLeft();
    for (const ns of ["drift-overview", "drift-switcher", "drift-power", "drift-clipboard", "drift-bar-popout"])
        assert.equal(pointerEnter(st, "DP-4", onLeft, layersWith(ns), ctx0()), null, ns);
    assert.equal(overlayOpen(layersWith("drift-dock", "drift-notifications", "drift-osd")), false);
    assert.equal(overlayOpen(null), false);
});

test("pointerEnter: not while the launcher is open for a search, nor where Landing already is; moves it from another screen", () => {
    const st = emptyLeft();
    assert.equal(pointerEnter(st, "DP-4", onLeft, {}, ctx0({ busy: true })), null);
    assert.equal(pointerEnter(st, "DP-4", onLeft, {}, ctx0({ landingOn: "DP-4" })), null);
    assert.equal(pointerEnter(st, "DP-4", onLeft, {}, ctx0({ landingOn: "DP-6" }))?.name, "DP-4");
});

test("pointerEnter: after Escape it stays away until the pointer has left the screen and come back", () => {
    const st = emptyLeft();
    let dismissed = "DP-4"; // Escape on the left
    assert.equal(pointerEnter(st, "DP-4", onLeft, {}, ctx0({ dismissed })), null);
    dismissed = stillDismissed(dismissed, "DP-4"); // a focus event on the same screen
    assert.equal(dismissed, "DP-4");
    dismissed = stillDismissed(dismissed, "DP-6"); // left it
    assert.equal(dismissed, "");
    assert.equal(pointerEnter(st, "DP-4", onLeft, {}, ctx0({ dismissed }))?.name, "DP-4");
});

test("pointerLeaveCloses: leaving closes only what the pointer brought up, and only while nothing was typed", () => {
    assert.equal(pointerLeaveCloses("DP-4", true, false, "DP-6"), true);
    assert.equal(pointerLeaveCloses("DP-4", true, true, "DP-6"), false);
    assert.equal(pointerLeaveCloses("DP-4", false, false, "DP-6"), false); // came up by a workspace switch
    assert.equal(pointerLeaveCloses("DP-4", true, false, "DP-4"), false);
    assert.equal(pointerLeaveCloses("", true, false, "DP-6"), false);
});

test("dismissedBy: a close under the pointer dismisses that screen, one elsewhere does not", () => {
    assert.equal(dismissedBy("DP-4", "DP-4"), "DP-4");
    assert.equal(dismissedBy("DP-4", "DP-6"), "");
    assert.equal(dismissedBy("", ""), "");
});

test("arrival: a window opening on a renamed Landing workspace is found by its name", () => {
    // openwindow: address,workspace name,class,title. Workspace 221 renamed "mail".
    assert.equal(arrival("openwindow", "55d1a0,mail,com.mitchellh.ghostty,Ghostty", 221, "mail"), "0x55d1a0");
    // The id is not what openwindow carries once the workspace has a name of its own.
    assert.equal(arrival("openwindow", "55d1a0,221,com.mitchellh.ghostty,Ghostty", 221, "mail"), "");
    // Not renamed: name and id are the same.
    assert.equal(arrival("openwindow", "55d1a0,31,kitty,kitty", 31, "31"), "0x55d1a0");
    assert.equal(arrival("openwindow", "55d1a0,31,kitty,kitty", 31, ""), "0x55d1a0");
    // Another workspace: nothing.
    assert.equal(arrival("openwindow", "55d1a0,term,com.mitchellh.ghostty,Ghostty", 221, "mail"), "");
    // movewindowv2: address,workspace id,workspace name. Moved here, or away to 222.
    assert.equal(arrival("movewindowv2", "0x55d1a0,221,mail", 221, "mail"), "0x55d1a0");
    assert.equal(arrival("movewindowv2", "55d1a0,222,term", 221, "mail"), "");
    // Other events and broken data.
    assert.equal(arrival("closewindow", "55d1a0", 221, "mail"), "");
    assert.equal(arrival("openwindow", "", 221, "mail"), "");
    assert.equal(arrival("openwindow", undefined, 221, "mail"), "");
});

test("dismissedNow: a window on the dismissed screen ends the dismissal", () => {
    const now = { "DP-6": { ws: 222, empty: false }, "DP-4": { ws: 21, empty: false } };
    assert.equal(dismissedNow("DP-6", now), "");
    assert.equal(dismissedNow("DP-6", { "DP-6": { ws: 221, empty: true } }), "DP-6");
    // A window elsewhere does not.
    assert.equal(dismissedNow("DP-6", { "DP-6": { ws: 221, empty: true }, "DP-4": { ws: 21, empty: false } }), "DP-6");
    assert.equal(dismissedNow("", now), "");
    assert.equal(dismissedNow("DP-6", null), "DP-6");
    assert.equal(dismissedNow("DP-9", now), "DP-9");
});

test("settings page: every description fits one line", () => {
    const qml = readFileSync(new URL("../../parts/landing/Settings.qml", import.meta.url), "utf8");
    const texts = [...qml.matchAll(/\bdescription: "([^"]*)"/g)].map(m => m[1]);
    assert.ok(texts.length > 0);
    for (const t of texts) assert.ok(t.length <= 70, `too long (${t.length}): ${t}`);
});
