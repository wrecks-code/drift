// Appearance's font lists (parts/style/fonts.js). Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const F = new Function(readFileSync(new URL("../../parts/style/fonts.js", import.meta.url), "utf8").replace(/^\.pragma library$/m, "") + "; return { family, options };")();
const offered = [["JetBrains Mono", "Tall"], ["Fira Code", "Round"], ["Noto Sans Mono", "Plain"]];

test("only JetBrainsMono Nerd Font installed: listed, and marked for the stored JetBrains Mono", () => {
    const have = ["JetBrainsMonoNL Nerd Font", "JetBrainsMono Nerd Font Propo", "JetBrainsMono Nerd Font Mono", "JetBrainsMono Nerd Font"];
    assert.deepEqual(F.options(offered, "JetBrains Mono", have), [{ value: "JetBrains Mono", label: "JetBrains Mono", detail: "Tall", family: "JetBrainsMono Nerd Font" }]);
    // Stored under the installed name: the same entry, marked by that name.
    assert.deepEqual(F.options(offered, "JetBrainsMono Nerd Font", have).map(o => o.value), ["JetBrainsMono Nerd Font"]);
    // Another font in use: a pick stores the family that is installed.
    assert.deepEqual(F.options(offered, "Noto Sans Mono", have.concat("Noto Sans Mono")).map(o => o.value), ["JetBrainsMono Nerd Font", "Noto Sans Mono"]);
});
test("a name's family: the exact one, else one that adds words, never another font", () => {
    assert.equal(F.family("Inter", ["Inter Tight", "Inter Variable", "Inter"]), "Inter");
    assert.equal(F.family("Inter", ["Inter Tight", "Inter Variable"]), "Inter Variable");
    assert.equal(F.family("JetBrains Mono", ["JetBrainsMonoNL Nerd Font"]), "");
    assert.equal(F.family("Inter", ["Interstate"]), "");
});
test("the font in use is always in the list, once", () => {
    assert.deepEqual(F.options(offered, "Comic Neue", ["Comic Neue", "Fira Code"]).map(o => [o.value, o.detail]), [["Comic Neue", ""], ["Fira Code", "Round"]]);
    assert.deepEqual(F.options(offered, "Gone", ["Fira Code"]).map(o => [o.value, o.detail]), [["Gone", "Not installed"], ["Fira Code", "Round"]]);
    assert.equal(F.options(offered, "Fira Code", ["Fira Code"]).length, 1);
});
