// The size scales (kit/qs/scale.js) and the hosts that hand them on: look.js for bar
// widgets, Ui for settings pages, Sizes for surfaces and popouts. Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const read = p => readFileSync(new URL(p, import.meta.url), "utf8");
const lib = p => read(p).replace(/^\.pragma library\s*$/m, "").replace(/^\.import .*$/gm, "");

const box = {};
vm.runInNewContext(lib("../../kit/qs/scale.js") + "\nthis.S = { radius, text, space, pad, icon };", box);
const S = box.S;
const steps = o => Object.values(o);

test("the scales have fixed steps", () => {
    assert.deepEqual(steps(S.radius), [4, 8, 14, 20, 28]);
    assert.deepEqual(steps(S.text), [12, 14, 17, 20, 24, 34]);
    assert.deepEqual(steps(S.space), [2, 4, 6, 8, 12, 16, 24]);
    // Two insets, each a space step.
    assert.deepEqual([S.pad.panel, S.pad.popout], [S.space.xl, S.space.l]);
    assert.deepEqual(steps(S.icon), [16, 20, 24, 32]);
});

test("look.js hands bar widgets steps of the scales, corners times the corner setting", () => {
    const L = { S, UI: { defaults: { font: "Manrope", monoFont: "JetBrains Mono" } }, P: { roles: {}, states: {}, role: () => "" }, Qt: { alpha: () => "", locale: () => null } };
    vm.runInNewContext(lib("../../kit/qs/look.js") + "\nthis.L = { defaults, drift };", L);
    const d = L.L.defaults;
    for (const k of ["textSize", "textXS", "textS", "textM", "textL"])
        assert.ok(steps(S.text).includes(d[k]), `${k} ${d[k]} is a text step`);
    for (const k of ["spaceXXS", "spaceXS", "spaceSM", "spaceS", "spaceM", "spaceL", "spaceXL", "pillPadding"])
        assert.ok(steps(S.space).includes(d[k]), `${k} ${d[k]} is a space step`);
    for (const k of ["iconL", "iconS", "iconM"])
        assert.ok(steps(S.icon).includes(d[k]), `${k} ${d[k]} is an icon step`);
    assert.ok(steps(S.radius).includes(d.radiusS));
    assert.equal(L.L.drift({}, "", {}, null, { corner: 0.5 }).radiusS, d.radiusS / 2);
    assert.equal(L.L.drift({}, "", {}).radiusS, d.radiusS);
    assert.equal(L.L.drift({}, "", {}, null, { mono: "Iosevka" }).monoFamily, "Iosevka");
});

test("look.js: the old names stay for drop-ins, each the value of its new key", () => {
    const L = { S, UI: { defaults: { font: "Manrope", monoFont: "JetBrains Mono" } }, P: { roles: {}, states: {}, role: () => "" }, Qt: { alpha: () => "", locale: () => null } };
    vm.runInNewContext(lib("../../kit/qs/look.js") + "\nthis.L = { defaults, drift, oldNames, withOldNames };", L);
    const half = L.L.drift({}, "", {}, null, { corner: 0.5 });
    for (const [old, now] of Object.entries(L.L.oldNames)) {
        assert.equal(L.L.defaults[old], L.L.defaults[now], old);
        assert.equal(half[old], half[now], old);
    }
    assert.equal(half.cornerRadius, L.L.defaults.radiusS / 2);
    const scaled = L.L.withOldNames(Object.assign(L.L.drift({}, "", {}), { iconL: 40 }));
    assert.equal(scaled.largeIconSize, 40, "a host's own change reaches the old name");
});

test("Ui and Sizes take every size from scale.js", () => {
    for (const f of ["../../kit/qs/Ui.qml", "../../kit/qs/Sizes.qml"]) {
        const sizes = read(f).split("\n").filter(l => /property real (spacing\w*|fontSize\w*|iconSize\w*|space\w+|text[A-Z]+|icon[A-Z]+):/.test(l));
        assert.ok(sizes.length > 10, f);
        for (const l of sizes)
            assert.match(l, /:\s*S\.(space|text|icon)\.\w+$/, `${f}: ${l.trim()}`);
    }
});
