// Unit tests for surfaces/overview/wallpaper.js: the picture each monitor's cards show.
// Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const load = f => readFileSync(new URL(`../../${f}`, import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "");
const ctx = {};
vm.runInNewContext(load("kit/qs/monitors.js") + load("surfaces/overview/wallpaper.js") + "\nthis.X = { connected, wallpaperFor };", ctx);
const { connected, wallpaperFor } = ctx.X;

// Two fake monitors as hyprctl gives them, as the Overview's `connected` is built.
const left = { name: "DP-4", description: "Maker A Model A 111 (DP-4)", model: "Model A", x: 0, y: 0 };
const right = { name: "DP-6", description: "Maker B Model B 222 (DP-6)", model: "Model B", x: 2560, y: 0 };
const conn = connected([right, left]);
// session.json's monitorWallpapers: only the left one has its own picture (the key is the description).
const store = { "Maker A Model A 111": "/pics/own.jpg" };
const own = key => typeof store[key] === "string" ? store[key] : "";

test("a monitor with its own picture shows it, one without shows the common picture", () => {
    assert.equal(wallpaperFor(true, own, "/pics/common.jpg", conn, "DP-4"), "/pics/own.jpg");
    assert.equal(wallpaperFor(true, own, "/pics/common.jpg", conn, "DP-6"), "/pics/common.jpg");
});

test("without One per monitor every monitor shows the common picture", () => {
    assert.equal(wallpaperFor(false, own, "/pics/common.jpg", conn, "DP-4"), "/pics/common.jpg");
});

test("a monitor Hyprland does not list shows the common picture", () => {
    assert.equal(wallpaperFor(true, own, "/pics/common.jpg", conn, "DP-9"), "/pics/common.jpg");
    assert.equal(wallpaperFor(true, own, "", [], "DP-4"), "");
});

test("a dock that renames the connector keeps the picture", () => {
    const renamed = connected([{ ...left, name: "DP-10", description: "Maker A Model A 111 (DP-10)" }]);
    assert.equal(wallpaperFor(true, own, "/pics/common.jpg", renamed, "DP-10"), "/pics/own.jpg");
});
