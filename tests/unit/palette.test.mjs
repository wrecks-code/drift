// The one fallback palette (kit/qs/palette.js): theming/colors.json's dark roles, and the
// hosts' fallbacks taken from it. Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const read = p => readFileSync(new URL(p, import.meta.url), "utf8");
const lib = p => read(p).replace(/^\.pragma library\s*$/m, "").replace(/^\.import .*$/gm, "");

const P = {};
vm.runInNewContext(lib("../../kit/qs/palette.js") + "\nthis.P = { roles, states, role };", P);
const { roles, states, role } = P.P;
const colors = JSON.parse(read("../../theming/colors.json"));

test("the fallback palette is theming/colors.json's dark roles", () => {
    assert.deepEqual({ ...roles }, colors.colors.dark);
});

test("a theme's role wins, a missing one falls back", () => {
    assert.equal(role({ on_surface: "#123456" }, "on_surface"), "#123456");
    assert.equal(role({}, "on_surface"), colors.colors.dark.on_surface);
    assert.equal(role(undefined, "surface"), colors.colors.dark.surface);
});

test("state layers have four levels", () => {
    assert.deepEqual({ ...states }, { hover: 0.08, pressed: 0.12, selected: 0.16, disabled: 0.38, quiet: 0.5, track: 0.24, shade: 0.24 });
});

test("look.js takes its colour defaults from the palette", () => {
    const S = {};
    vm.runInNewContext(lib("../../kit/qs/scale.js") + "\nthis.S = { radius, text, space, pad, icon };", S);
    const L = { S: S.S, UI: { defaults: { font: "Manrope", monoFont: "JetBrains Mono" } }, P: { roles, states, role }, Qt: { alpha: (c, a) => `alpha(${c},${a})`, locale: () => null } };
    vm.runInNewContext(lib("../../kit/qs/look.js") + "\nthis.L = { defaults, drift };", L);
    const d = L.L.defaults;
    assert.equal(d.textColor, roles.on_surface);
    assert.equal(d.surface, roles.surface);
    assert.equal(d.surfaceVariantText, roles.on_surface_variant);
    assert.equal(d.primary, roles.primary);
    // drift() with an empty theme is the defaults (what tests and a bare host measure).
    const empty = L.L.drift({}, "", {});
    for (const k of ["textColor", "mutedColor", "surface", "surfaceText", "primary", "error", "outline"])
        assert.equal(String(empty[k]), String(d[k]), k);
});

test("no host keeps a colour of its own as a fallback", () => {
    for (const f of ["../../kit/qs/Ui.qml", "../../kit/qs/look.js", "../../kit/qs/DriftSettings.qml", "../../surfaces/bar/bar/BarLook.qml"])
        assert.doesNotMatch(read(f), /"#[0-9a-fA-F]{3,8}"|Qt\.rgba\(/, f);
});
