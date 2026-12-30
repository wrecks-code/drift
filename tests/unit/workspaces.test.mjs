// Unit tests for surfaces/bar/bar/workspaces.js, which workspace dots a monitor's bar shows, and
// kit/bar/tray.js, the tray items' names. Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const ctx = {};
vm.runInNewContext(readFileSync(new URL("../../surfaces/bar/bar/workspaces.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "") + "\nthis.W = { forMonitor, shown };", ctx);
const W = ctx.W;

const workspaces = [
    { id: 12, monitor: "DP-6" },
    { id: 4, monitor: "DP-6" },
    { id: 10, monitor: "DP-4" },
    { id: -98, name: "special:magic", monitor: "DP-6" },
    { id: 5, monitor: "DP-6" }
];
const monitors = [{ name: "DP-6", activeWorkspace: { id: 5 } }, { name: "DP-4", activeWorkspace: { id: 10 } }];

test("forMonitor: this monitor's normal workspaces by id, the active one marked", () => {
    assert.deepEqual(JSON.parse(JSON.stringify(W.forMonitor(workspaces, monitors, "DP-6"))), [
        { id: 4, active: false },
        { id: 5, active: true },
        { id: 12, active: false }
    ]);
});

test("forMonitor: nothing for an unknown monitor or unreadable hyprctl", () => {
    assert.equal(W.forMonitor(workspaces, monitors, "HDMI-1").length, 0);
    assert.equal(W.forMonitor(null, null, "DP-6").length, 0);
});

test("shown: only with two or more workspaces on the monitor", () => {
    assert.equal(W.shown(W.forMonitor(workspaces, monitors, "DP-4")), false);
    assert.equal(W.shown(W.forMonitor(workspaces, monitors, "DP-6")), true);
    assert.equal(W.shown(null), false);
});

// kit/bar/tray.js: the name a tray item shows in the bar's tooltip and on the Bar settings page.
const trayCtx = {};
vm.runInNewContext(readFileSync(new URL("../../kit/bar/tray.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "") + "\nthis.T = { name, appId, click };", trayCtx);
const Tray = trayCtx.T;

test("tray: the tooltip title first, then the title, then the id without its status suffix", () => {
    assert.equal(Tray.name({ id: "x", tooltipTitle: "Steam", title: "steam" }), "Steam");
    assert.equal(Tray.name({ id: "x", tooltipTitle: "", title: "Chat" }), "Chat");
    assert.equal(Tray.name({ id: "Chat_status_icon_1" }), "Chat");
});

test("tray: a bare number is a Windows app, as id or as title", () => {
    assert.equal(Tray.name({ id: "16777227", title: "16777227" }), "Windows app");
    assert.equal(Tray.name({ id: "xembed", title: "16777227" }), "xembed");
});

test("tray: a click closes the window in view of an app that lives in the tray, else it is the app's own", () => {
    const app = Tray.appId({ id: "chat_status_icon_1" });
    assert.equal(app, "chat");
    assert.equal(Tray.appId({ id: "4711" }), "");
    const win = (over = {}) => ({ address: "0xa", class: "Chat", mapped: true, hidden: false, workspace: { id: 9 }, ...over });
    const click = (clients, known, name = app) => JSON.parse(JSON.stringify(Tray.click(name, clients, [9, 30], known)));
    assert.deepEqual(click([], []), { lives: true, close: [] });
    assert.deepEqual(click([win()], ["chat"]), { lives: false, close: ["0xa"] });
    // Never seen in the tray without its window: closing it could end the app.
    assert.deepEqual(click([win()], []), { lives: false, close: [] });
    // On a workspace nobody sees: the app brings it up.
    assert.deepEqual(click([win({ workspace: { id: 4 } })], ["chat"]), { lives: false, close: [] });
    assert.deepEqual(click([win({ class: "other" })], ["chat"]), { lives: true, close: [] });
    assert.deepEqual(click([win()], [], ""), { lives: false, close: [] });
    assert.deepEqual(click(undefined, ["chat"]).close, []);
});
