// Unit tests for parts/keyboardLayout/layout.js: the active layout from Hyprland's keyboard list.
// Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const ctx = {};
vm.runInNewContext(readFileSync(new URL("../../parts/keyboardLayout/layout.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "") + "\nthis.L = { read, label };", ctx);
const L = ctx.L;
const plain = x => JSON.parse(JSON.stringify(x));
const kb = (layout, variant, idx, extra = {}) => ({ layout, variant, active_layout_index: idx, main: false, ...extra });

test("read: the codes and the active one", () => {
    assert.deepEqual(plain(L.read({ keyboards: [kb("de,us", ",", 1)] })), { codes: ["de", "us"], active: 1 });
});

test("read: the main keyboard wins, else the first", () => {
    const r = { keyboards: [kb("de", "", 0), kb("de,us", ",", 1, { main: true })] };
    assert.deepEqual(plain(L.read(r)), { codes: ["de", "us"], active: 1 });
    assert.deepEqual(plain(L.read({ keyboards: [kb("de", "", 0), kb("us", "", 0)] })), { codes: ["de"], active: 0 });
});

test("read: a layout used twice keeps its variant", () => {
    assert.deepEqual(plain(L.read({ keyboards: [kb("us,us", ",intl", 1)] })), { codes: ["us", "us(intl)"], active: 1 });
});

test("read: nothing usable gives null, a wild index stays in range", () => {
    assert.equal(L.read(null), null);
    assert.equal(L.read({ keyboards: [] }), null);
    assert.equal(L.read({ keyboards: [kb("", "", 0)] }), null);
    assert.equal(L.read({ keyboards: [kb("de,us", "", 7)] }).active, 1);
});

test("label: empty while only one layout is set, else the active code", () => {
    assert.equal(L.label(L.read({ keyboards: [kb("de", "", 0)] })), "");
    assert.equal(L.label(null), "");
    assert.equal(L.label(L.read({ keyboards: [kb("de,us", ",", 0)] })), "de");
    assert.equal(L.label(L.read({ keyboards: [kb("de,us", ",", 1)] })), "us");
});
