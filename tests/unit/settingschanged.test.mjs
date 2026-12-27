// Unit tests for the words on Settings → Changed (surfaces/settings/changed.js over search.js `rows`)
// and for the rule on segments, over every key every part declares: a name of its row, the
// value in the row's own words, never a key, a stored word or JSON; no segments with more than four
// options.
// Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { existsSync, readFileSync, readdirSync } from "node:fs";

const text = f => readFileSync(new URL("../../" + f, import.meta.url), "utf8");
const strip = s => s.replace(/^\.pragma library$/m, "").replace(/^\.import.*$/gm, "");
const S = new Function(strip(text("parts/settings/search.js")) + "; return { rows, jsImports };")();
const Dur = new Function(strip(text("kit/bar/duration.js")) + "; return { spoken, days };")();
const C = new Function("Dur", strip(text("surfaces/settings/changed.js")) + "; return { words, label };")(Dur);
const DS = new Function(strip(text("kit/qs/settings.js")) + "; return { parseDefaults };")();

const parts = readdirSync(new URL("../../parts/", import.meta.url)).filter(id => existsSync(new URL(`../../parts/${id}/Settings.qml`, import.meta.url))).map(id => {
    const part = JSON.parse(text(`parts/${id}/part.json`));
    const qml = text(`parts/${id}/Settings.qml`);
    const modules = Object.fromEntries(S.jsImports(qml).map(m => [m.alias, text(`parts/${id}/${m.file}`)]));
    return { id, declared: part.settings || {}, defaults: DS.parseDefaults(text(`parts/${id}/defaults.js`)), rows: S.rows(qml, part.settings, modules) };
});

// What a key can hold: its default, each option, the ends of its range, the other side of a switch,
// a list of one and of three, a word no row knows.
function samples(d, e) {
    const out = [d];
    if (Array.isArray(e.options))
        out.push(...e.options.map(o => o.value));
    if (e.min !== undefined)
        out.push(e.min, e.max);
    if (typeof d === "boolean")
        out.push(!d);
    else if (typeof d === "number")
        out.push(0, 1, d + 1);
    else if (Array.isArray(d))
        out.push([], ["someThing"], [{ aKey: 1 }, "b", "c"]);
    else if (typeof d === "string")
        out.push("", "someWord", ["someThing", "other"], { aKey: "x" });
    return out;
}
const typed = /^Drift(Text|FieldRow|FolderRow|NumberRow|TimeRow)$/;

test("Changed: every key of every part has a name and its values in words, no key and no JSON", () => {
    assert.ok(parts.length > 25);
    const bad = [];
    let keys = 0, unsaid = 0;
    for (const p of parts)
        for (const [key, d] of Object.entries(p.defaults)) {
            keys++;
            const e = p.declared[key] || {}, row = p.rows[key];
            const name = C.label(key, p.rows);
            if (!name || name === key || /[a-z][A-Z]/.test(name.replace(/YouTube|OpenRGB|SteamGrid\w*|MangoHud|PipeWire|GameMode/g, "")) || name === "A setting of this page")
                bad.push(`${p.id}.${key}: named "${name}"`);
            if (C.words(key, d, d, row, e) === "")
                unsaid++;
            for (const v of samples(d, e)) {
                const w = C.words(key, v, d, row, e);
                const own = typeof v === "string" && (typed.test(row?.type) || e.options === "computed");
                if (typeof w !== "string" || /[{}[\]"]|undefined|null|NaN|object/.test(w) || (!own && (w === key || /[a-z][A-Z]/.test(w))))
                    bad.push(`${p.id}.${key} = ${JSON.stringify(v)}: "${w}"`);
            }
        }
    assert.deepEqual(bad, []);
    assert.ok(keys > 200, keys);
    // "Changed" instead of words is for the few whose labels only the page can make.
    assert.ok(unsaid <= 3, `${unsaid} defaults cannot be said in words`);
});

test("Changed: a declared option is called what its row calls it", () => {
    for (const p of parts)
        for (const [key, e] of Object.entries(p.declared))
            for (const o of Array.isArray(e.options) && !e.words ? e.options : [])
                if (o.label)
                    assert.equal(C.words(key, o.value, p.defaults[key], p.rows[key], e), o.label, `${p.id}.${key}`);
});

test("Changed: times, units, lists and names", () => {
    const row = { type: "DriftSlider", unit: "", options: [] };
    assert.equal(C.words("stayMs", 2500, 1500, row, {}), "2.5 s");
    assert.equal(C.words("stayMs", 250, 1500, row, {}), "250 ms");
    assert.equal(C.words("lockMinutes", 90, 15, row, {}), "1 h 30 min");
    assert.equal(C.words("keepDays", 1, 7, row, {}), "1 day");
    assert.equal(C.words("gap", 5, 12, Object.assign({}, row, { unit: "px" }), {}), "5 px");
    assert.equal(C.words("dimPercent", 40, 50, row, {}), "40%");
    assert.equal(C.words("list", ["a"], [], null, { count: "widget" }), "1 widget");
    assert.equal(C.words("list", ["a", "b"], [], null, {}), "2 entries");
    assert.equal(C.words("list", [], [], null, {}), "None");
    assert.equal(C.words("lock", 0, 15, row, { words: { 0: "Never" } }), "Never");
    assert.equal(C.words("mode", "someWord", "a", { type: "DriftSelect", unit: "", options: [] }, {}), "");
    const rows = { from: { label: "From", card: "Quiet hours" }, name: { label: "App name on hover", card: "Dock" }, a: { label: "Show", card: "Look" } };
    assert.equal(C.label("from", rows), "Quiet hours: From");
    assert.equal(C.label("name", rows), "App name on hover");
    assert.equal(C.label("a", rows), "Show");
});

// The declared lists; what a page works out itself is counted on the loaded page (settingslayout).
test("no segments row has more than four declared options: more are a dropdown", () => {
    let seen = 0;
    for (const p of parts)
        for (const [key, row] of Object.entries(p.rows)) {
            const options = p.declared[key]?.options;
            if (/^DriftSegments(Row)?$/.test(row.type) && Array.isArray(options)) {
                seen++;
                assert.ok(options.length <= 4, `${p.id}.${key}: ${options.length} segments; use DriftSelect`);
            }
        }
    assert.ok(seen > 20, seen);
});
