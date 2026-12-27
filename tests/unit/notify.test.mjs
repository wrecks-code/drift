// Unit tests for kit/qs/notify.js: Drift's own notifications, one app name.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const ctx = {};
vm.runInNewContext(readFileSync(new URL("../../kit/qs/notify.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "") + "\nthis.N = { args, APP };", ctx);
const N = ctx.N;

test("one app name, the summary and body last", () => {
    assert.deepEqual([...N.args({ summary: "Wallpaper kept", body: "Saved as a.png" })], ["notify-send", "-a", "Drift", "Wallpaper kept", "Saved as a.png"]);
    assert.deepEqual([...N.args({ summary: "Only a title" })], ["notify-send", "-a", "Drift", "Only a title", ""]);
});

test("urgency, icon, actions and a timeout", () => {
    assert.deepEqual([...N.args({ urgency: "critical", icon: "battery-caution", summary: "Battery low", body: "5 %" })],
        ["notify-send", "-a", "Drift", "-u", "critical", "-i", "battery-caution", "Battery low", "5 %"]);
    assert.deepEqual([...N.args({ icon: "network-wireless", actions: { default: "Open", open: "Sign in" }, timeoutMs: 5000, summary: "s", body: "b" })],
        ["notify-send", "-a", "Drift", "-i", "network-wireless", "-A", "default=Open", "-A", "open=Sign in", "-t", "5000", "s", "b"]);
});
