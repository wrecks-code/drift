// Unit tests for parts/media/media.js. Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const source = readFileSync(new URL("../../parts/media/media.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "");
const ctx = {};
vm.runInNewContext(source + "\nthis.M = { trackTime, shown, line, chosen, seekTo };", ctx);
const M = ctx.M;

test("track time: m:ss, h:mm:ss past an hour, nothing when unknown", () => {
    assert.equal(M.trackTime(0), "0:00");
    assert.equal(M.trackTime(187.9), "3:07");
    assert.equal(M.trackTime(3765), "1:02:45");
    assert.equal(M.trackTime(-1), "");
    assert.equal(M.trackTime(NaN), "");
    assert.equal(M.trackTime(Infinity), "");
});

test("shown: while it plays; after a pause for the hold, then gone; none without a player", () => {
    const min = 60000;
    assert.equal(M.shown(false, true, 0, 0, 5), false);
    assert.equal(M.shown(true, true, 0, 0, 0), true);
    assert.equal(M.shown(true, false, 1000, 1000 + 4 * min, 5), true);
    assert.equal(M.shown(true, false, 1000, 1000 + 5 * min, 5), false);
    assert.equal(M.shown(true, false, 1000, 1000 + 999 * min, -1), true);
    assert.equal(M.shown(true, false, 1000, 1001, 0), false);
    // Paused before the widget saw it play: no hold to count from.
    assert.equal(M.shown(true, false, 0, 5000, 5), false);
});

test("line: the title, else the player's name", () => {
    assert.equal(M.line("  Song ", "Spotify"), "Song");
    assert.equal(M.line("", "Spotify"), "Spotify");
    assert.equal(M.line(undefined, undefined), "");
});

test("chosen: the picked player while it runs, else the followed one, else the first", () => {
    const ps = [{ key: "a" }, { key: "b" }];
    assert.equal(M.chosen(ps, "b", "a"), "b");
    assert.equal(M.chosen(ps, "gone", "a"), "a");
    assert.equal(M.chosen(ps, "", ""), "a");
    assert.equal(M.chosen([], "b", ""), "");
});

test("seek: a fraction of the track, inside it", () => {
    assert.equal(M.seekTo(0.5, 200), 100);
    assert.equal(M.seekTo(1.4, 200), 200);
    assert.equal(M.seekTo(-0.2, 200), 0);
    assert.equal(M.seekTo(0.5, 0), 0);
});
