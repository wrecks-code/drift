// Unit tests for kit/qs/settings.js, the one way every part reads its settings, and for
// the defaults.js files it reads them against. Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync, existsSync } from "node:fs";
import vm from "node:vm";

const load = (url, expose) => {
    const ctx = {};
    vm.runInNewContext(readFileSync(url, "utf8").replace(/^\.pragma library\s*$/m, "") + `\nthis.out = ${expose};`, ctx);
    return ctx.out;
};
const S = load(new URL("../../kit/qs/settings.js", import.meta.url), "{ value, read, parseDefaults, list }");
const D = { flag: true, off: false, count: 8, ratio: 0.5, mode: "auto", text: "" };

test("unset, null and empty fall back to the default", () => {
    for (const data of [undefined, null, {}, { flag: null, count: "", mode: undefined }])
        assert.deepEqual({ ...S.read(data, D) }, D);
});

test("booleans: true/'true' are true, everything else false (some are stored as text)", () => {
    assert.equal(S.value({ flag: false }, D, "flag"), false);
    assert.equal(S.value({ flag: "false" }, D, "flag"), false);
    assert.equal(S.value({ off: "true" }, D, "off"), true);
    assert.equal(S.value({ off: true }, D, "off"), true);
    assert.equal(S.value({ off: 1 }, D, "off"), false);
});

test("numbers: numeric text is a number, 0 stays 0, garbage gets the default", () => {
    assert.equal(S.value({ count: "12" }, D, "count"), 12);
    assert.equal(S.value({ count: 0 }, D, "count"), 0);
    assert.equal(S.value({ ratio: "0.25" }, D, "ratio"), 0.25);
    assert.equal(S.value({ count: "fast" }, D, "count"), 8);
});

test("lists: an array as is, comma older text split, emptied \",\" is []", () => {
    const L = { items: ["a", "b"] };
    const plain = v => JSON.parse(JSON.stringify(v));
    assert.deepEqual(plain(S.value({ items: ["x, y", "z"] }, L, "items")), ["x, y", "z"]);
    assert.deepEqual(plain(S.value({ items: " a, b ,, c " }, L, "items")), ["a", "b", "c"]);
    assert.deepEqual(plain(S.value({ items: "," }, L, "items")), []);
    assert.deepEqual(plain(S.value({ items: [] }, L, "items")), []);
    assert.deepEqual(plain(S.value({ items: "" }, L, "items")), ["a", "b"]);
    assert.deepEqual(plain(S.value({ items: 12 }, L, "items")), ["a", "b"]);
    assert.deepEqual(plain(S.list('["sda1","nvme0n1p2"]')), ["sda1", "nvme0n1p2"]);
    assert.deepEqual(plain(S.list(undefined)), []);
});

test("strings come back as stored", () => {
    assert.equal(S.value({ mode: "manual" }, D, "mode"), "manual");
    assert.equal(S.value({ text: "x" }, D, "text"), "x");
});

test("read() returns exactly the keys of defaults, nothing else stored", () => {
    assert.deepEqual(Object.keys(S.read({ count: 3, stray: 1 }, D)).sort(), Object.keys(D).sort());
});

// Every part's defaults.js: loads in plain JS (as QML's .pragma library does) and holds only
// JSON-able values, so lint, the settings page and the code agree on types.
const parts = new URL("../../parts/", import.meta.url);
for (const id of readdirSync(parts)) {
    const file = new URL(`${id}/defaults.js`, parts);
    if (!existsSync(file))
        continue;
    test(`${id}/defaults.js loads and holds plain values`, () => {
        const d = load(file, "defaults");
        // Empty for pages that change the system and keep nothing of their own (Sound, Wi-Fi, …).
        assert.ok(d && typeof d === "object" && !Array.isArray(d));
        for (const [k, v] of Object.entries(d))
            assert.ok(["boolean", "number", "string"].includes(typeof v) || (Array.isArray(v) && v.every(x => ["number", "string"].includes(typeof x))), `${k}: ${typeof v}`);
        // The bar reads it as text (kit/qs/Parts): the same values.
        assert.equal(JSON.stringify(S.parseDefaults(readFileSync(file, "utf8"))), JSON.stringify(d));
    });
}

test("parseDefaults: text that isn't one key a line is refused", () => {
    assert.equal(S.parseDefaults("var defaults = { a: 1 };"), null);
    assert.equal(S.parseDefaults("var defaults = {\n    a: nope,\n};"), null);
    assert.equal(JSON.stringify(S.parseDefaults("var defaults = {\n    // why\n    a: 1,\n    b: \"x\"\n};")), '{"a":1,"b":"x"}');
});
