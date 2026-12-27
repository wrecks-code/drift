import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

// Region & Location's place search (parts/region/places.js).
const src = readFileSync(new URL("../../parts/region/places.js", import.meta.url), "utf8").replace(/^\.pragma library$/m, "");
const P = new Function(src + "; return { url, parse, stored, nameAt };")();

test("asked only with two letters or more, the name encoded", () => {
    assert.equal(P.url(" m "), "");
    assert.match(P.url(" Bad Tölz "), /^https:\/\/geocoding-api\.open-meteo\.com\/v1\/search\?.*name=Bad%20T%C3%B6lz$/);
});

test("the answer's places, as the store keeps them", () => {
    const got = P.parse(JSON.stringify({ results: [
        { name: "Munich", admin1: "Bavaria", country: "Germany", latitude: 48.13743, longitude: 11.57549, elevation: 524 },
        { name: "Singapore", admin1: "Singapore", country: "Singapore", latitude: 0, longitude: 103.85 },
        { name: "Broken" }] }));
    assert.deepEqual(got, [
        { name: "Munich", detail: "Bavaria, Germany", latitude: "48.13743", longitude: "11.57549", elevation: "524" },
        { name: "Singapore", detail: "", latitude: "0", longitude: "103.85", elevation: "" }]);
    assert.deepEqual(got.map(P.stored), ["Munich, Bavaria, Germany (48.13743, 11.57549)", "Singapore (0, 103.85)"]);
    assert.equal(P.nameAt(P.stored(got[0]), "48.13743", "11.57549"), "Munich, Bavaria, Germany");
    assert.equal(P.nameAt(P.stored(got[0]), "48.2", "11.57549"), "", "other coordinates typed since");
    assert.equal(P.nameAt("", "", ""), "");
});

test("nothing found is an empty list, an error or no JSON throws", () => {
    assert.deepEqual(P.parse('{"generationtime_ms": 0.5}'), []);
    assert.throws(() => P.parse('{"error": true, "reason": "limit"}'), /limit/);
    assert.throws(() => P.parse(""));
});
