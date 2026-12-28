// Unit tests for kit/bar/units.js (one style for sizes, percentages and rates) and the repo
// check that only that style is written. Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";

const src = readFileSync(new URL("../../kit/bar/units.js", import.meta.url), "utf8").replace(/^\.pragma library$/m, "");
const U = new Function(src + "; return { percent, bytes, short, number, rate, wind, pending };")();

test("percent: a whole number, no space", () => {
    assert.equal(U.percent(78.4), "78%");
    assert.equal(U.percent(0), "0%");
    assert.equal(U.percent("x"), "0%");
});
test("bytes: decimal, one decimal below 10, a space; short drops it and the B", () => {
    assert.equal(U.bytes(7.8e9), "7.8 GB");
    assert.equal(U.bytes(206e9), "206 GB");
    assert.equal(U.bytes(1.5e12), "1.5 TB");
    assert.equal(U.bytes(512e6), "512 MB");
    assert.equal(U.bytes(0), "0 B");
    assert.equal(U.short(7.8e9), "7.8G");
    assert.equal(U.short(206e9), "206G");
});
test("rate: Mbit/s or MB/s, one decimal below 10", () => {
    assert.equal(U.rate(2.4, false), "2.4 Mbit/s");
    assert.equal(U.rate(96, true), "12 MB/s");
    assert.equal(U.number(80, true), "10");
});
test("wind: from km/h; without a unit picked it follows the temperature", () => {
    const { defaults } = new Function(readFileSync(new URL("../../parts/region/defaults.js", import.meta.url), "utf8").replace(/^\.pragma library$/m, "") + "; return { defaults };")();
    assert.equal(U.wind(20, defaults.windUnit, false), "20 km/h");
    assert.equal(U.wind(20, defaults.windUnit, true), "12 mph");
    for (const f of [false, true]) {
        assert.equal(U.wind(20, "kmh", f), "20 km/h");
        assert.equal(U.wind(20, "mph", f), "12 mph");
        assert.equal(U.wind(20, "ms", f), "6 m/s");
    }
});
test("pending: the dots without a space", () => {
    assert.equal(U.pending("Pairing …"), "Pairing…");
    assert.equal(U.pending("Checking"), "Checking…");
});
test("the repo writes one percent style: no space before the sign", () => {
    const root = new URL("../../", import.meta.url);
    const found = [];
    const walk = dir => {
        for (const e of readdirSync(new URL(dir, root), { withFileTypes: true })) {
            const path = dir + e.name;
            if (e.isDirectory()) {
                if (path !== "kit/services/lib")
                    walk(path + "/");
            } else if (/\.(qml|js|mjs|py|lua)$/.test(e.name)) {
                readFileSync(new URL(path, root), "utf8").split("\n").forEach((line, n) => {
                    if (/[0-9] %([^a-zA-Z0-9]|$)/.test(line))
                        found.push(`${path}:${n + 1}`);
                });
            }
        }
    };
    ["parts/", "kit/", "surfaces/"].forEach(walk);
    assert.deepEqual(found, []);
});
