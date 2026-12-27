import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const src = readFileSync(new URL("../../parts/input/xkb.js", import.meta.url), "utf8").replace(/^\.pragma library$/m, "");
const X = new Function(src + "; return { parseLayouts, label, search, cursorThemes, cursorTiles, cursorFor };")();

const LST = `! model
  pc105           Generic 105-key PC

! layout
  us              English (US)
  de              German
  ch              German (Switzerland)

! variant
  intl            us: English (US, intl., with dead keys)
  nodeadkeys      de: German (no dead keys)

! option
  grp                  Switching to another layout
`;
const all = X.parseLayouts(LST);

test("XKB's list: layouts, then variants as layout(variant), no models or options", () => {
    assert.deepEqual(all.map(l => l.value), ["us", "de", "ch", "us(intl)", "de(nodeadkeys)"]);
    assert.equal(X.label(all, "de(nodeadkeys)"), "German (no dead keys)");
    assert.equal(X.label(all, "xx"), "xx", "unknown: its XKB name");
});


test("search: every word, plain layouts first, the picked ones left out", () => {
    assert.deepEqual(X.search(all, "german", [], 6).map(l => l.value), ["de", "ch", "de(nodeadkeys)"]);
    assert.deepEqual(X.search(all, "German  dead", [], 6).map(l => l.value), ["de(nodeadkeys)"]);
    assert.deepEqual(X.search(all, "german", ["de"], 1).map(l => l.value), ["ch"]);
    assert.deepEqual(X.search(all, "  ", [], 6), []);
    assert.deepEqual(X.search(all, "intl", [], 6).map(l => l.value), ["us(intl)"], "the XKB name counts too");
});

test("cursor themes: each once, sorted, the one in use kept", () => {
    assert.deepEqual(X.cursorThemes("Yaru\nAdwaita\ndefault\nAdwaita\n", "Bibata-Modern-Ice"), ["Adwaita", "Bibata-Modern-Ice", "Yaru"]);
    assert.deepEqual(X.cursorThemes("", ""), []);
});

test("cursor tiles: one per theme, its mirrored copy by the hand", () => {
    const names = ["Adwaita", "Ice", "Ice-Right", "Only-Right"];
    const values = (current, left) => X.cursorTiles(names, current, left).map(o => o.value);
    assert.deepEqual(values("Adwaita", false), ["Adwaita", "Ice", "Only-Right"]);
    assert.deepEqual(values("Adwaita", true), ["Adwaita", "Ice-Right", "Only-Right"]);
    assert.deepEqual(values("Ice-Right", false), ["Adwaita", "Ice-Right", "Only-Right"], "a stored one stays what it is");
    assert.deepEqual(X.cursorTiles(names, "", false).map(o => o.label), ["Adwaita", "Ice", "Only Right"]);
    assert.equal(X.cursorFor("Ice", names, true), "Ice-Right");
    assert.equal(X.cursorFor("Ice-Right", names, false), "Ice");
    assert.equal(X.cursorFor("Adwaita", names, true), "Adwaita");
    assert.equal(X.cursorFor("Only-Right", names, false), "Only-Right");
});
