// Unit tests for surfaces/settings/fit.js: Drift Settings opens large, fits the work area of
// the monitor it opens on, so Hyprland's centring never puts its top under the bar, and keeps
// the size the user gave it per monitor size. The real window: `drift test settingswindow`.
// Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const src = readFileSync(new URL("../../surfaces/settings/fit.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "");
const F = new Function(src + "\nreturn { WANT, LEAST, size, key, read, keep, focused, place };")();
const mon = (width, height, extra) => Object.assign({ width, height, scale: 1, transform: 0, reserved: [0, 55, 0, 0] }, extra);

test("a large monitor gets the full 1500 × 1100", () => {
    assert.deepEqual(F.size(mon(2560, 1440), 12), { width: 1500, height: 1100 });
    assert.deepEqual(F.size(mon(3840, 2160), 12), { width: 1500, height: 1100 });
});

test("a smaller monitor: the work area, bar and gaps off", () => {
    assert.deepEqual(F.size(mon(1920, 1080), 12), { width: 1500, height: 1080 - 55 - 24 });
    assert.deepEqual(F.size(mon(1280, 800), 12), { width: 1280 - 24, height: 800 - 55 - 24 });
    assert.equal(F.size(mon(1280, 800), 40).height, 800 - 55 - 80);
    assert.equal(F.size(mon(1280, 800, { reserved: [0, 55, 0, 60] }), 12).height, 800 - 55 - 60 - 24);
});

test("scale and a turned monitor count in layout pixels", () => {
    // The laptop: 3000 × 1876 at 2 is 1500 × 938.
    assert.deepEqual(F.size(mon(3000, 1876, { scale: 2 }), 12), { width: 1476, height: 859 });
    assert.deepEqual(F.size(mon(1920, 1080, { transform: 1 }), 12), { width: 1056, height: 1100 });
    assert.equal(F.key(mon(3000, 1876, { scale: 2 })), "1500x938");
    assert.equal(F.key(mon(1920, 1080, { transform: 1 })), "1080x1920");
});

test("no monitor or a broken one: the full size, and nothing is kept", () => {
    assert.deepEqual(F.size(null, 12), { width: 1500, height: 1100 });
    assert.deepEqual(F.size({ width: 0, height: 0 }, 12), { width: 1500, height: 1100 });
    assert.deepEqual(F.size(mon(1280, 800, { reserved: null }), 12), { width: 1256, height: 776 });
    assert.deepEqual(F.keep({ a: 1 }, null, 900, 700), { a: 1 });
});

test("a kept size comes back on a monitor of that size only, and never past its work area", () => {
    const kept = F.keep(F.keep({}, mon(2560, 1440), 1300.4, 900), mon(1280, 800), 1000, 600);
    assert.deepEqual(kept, { "2560x1440": { width: 1300, height: 900 }, "1280x800": { width: 1000, height: 600 } });
    const again = F.read(JSON.stringify(kept));
    assert.deepEqual(F.size(mon(2560, 1440), 12, again), { width: 1300, height: 900 });
    assert.deepEqual(F.size(mon(1280, 800), 12, again), { width: 1000, height: 600 });
    assert.deepEqual(F.size(mon(1920, 1080), 12, again), { width: 1500, height: 1001 });
    assert.deepEqual(F.size(mon(1280, 800), 12, { "1280x800": { width: 5000, height: 5000 } }), { width: 1256, height: 721 });
    assert.deepEqual(F.size(mon(1280, 800), 12, { "1280x800": { width: 10, height: 10 } }), F.LEAST);
});

test("a missing or broken file is no size", () => {
    for (const text of ["", "{", "[]", "3", "null"])
        assert.deepEqual(F.read(text), {}, text);
    assert.deepEqual(F.size(mon(2560, 1440), 12, { "2560x1440": { width: "x" } }), F.WANT);
});

test("focused: the monitor a new window opens on", () => {
    assert.equal(F.focused([{ name: "A" }, { name: "B", focused: true }]).name, "B");
    assert.equal(F.focused([]), null);
    assert.equal(F.focused(null), null);
});

test("place: the window's monitor, and whether its size is the user's", () => {
    const mons = [{ id: 0 }, { id: 1 }];
    const at = extra => F.place([{ class: "x", monitor: 0 }, Object.assign({ class: "drift-settings", monitor: 1, floating: true, fullscreen: 0 }, extra)], mons);
    assert.deepEqual(at({}), { monitor: mons[1], sized: true });
    assert.equal(at({ floating: false }).sized, false);
    assert.equal(at({ fullscreen: 1 }).sized, false);
    assert.equal(F.place([], mons), null);
    assert.equal(F.place(null, null), null);
});
