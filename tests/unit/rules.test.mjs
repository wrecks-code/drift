import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

// Settings → Window Rules' logic (parts/rules/rules.js): a new rule, what a rule shows, the apps
// to pick from, the monitor choices and the stored rules that can't be used.
const src = readFileSync(new URL("../../parts/rules/rules.js", import.meta.url), "utf8").replace(/^\.pragma library$/m, "");
const R = new Function(src + "; return { fresh, form, problem, subtitle, screenChoices, appChoices, put, removeAt, broken };")();

const SCREENS = [{ desc: "Zenit Communications Inc ZEN PZ270Q EXMPLE000002", label: "ZEN PZ270Q" }];

test("a new rule floats and centres, and is ready to add", () => {
    assert.equal(R.problem(R.fresh("org.gnome.Calculator")), "");
    assert.equal(R.problem(R.fresh("")), "Pick an app");
    assert.equal(R.problem(Object.assign(R.fresh("foot"), { place: "" })), "Pick what it does");
    assert.equal(R.problem(Object.assign(R.fresh("foot"), { place: "", workspace: "3" })), "");
});

test("a rule's line says what it does, size and centre only when it floats", () => {
    assert.equal(R.subtitle(Object.assign(R.fresh("x"), { size: "medium" }), SCREENS), "Float  ·  Medium  ·  Centre");
    assert.equal(R.subtitle({ app: "x", place: "tile", size: "large", center: true, workspace: "3", monitor: "Zenit Communications Inc ZEN", opaque: true }, SCREENS),
        "Tile  ·  Workspace 3  ·  ZEN PZ270Q  ·  Never see-through");
    assert.equal(R.subtitle({ app: "x", monitor: "Acme U2700" }, SCREENS), "Acme U2700 (not connected)");
});

test("the monitor choices keep a stored one that is not connected", () => {
    assert.deepEqual(R.screenChoices(SCREENS, "").map(c => c.label), ["Any", "ZEN PZ270Q"]);
    assert.deepEqual(R.screenChoices(SCREENS, "Acme U2700").map(c => c.label), ["Any", "ZEN PZ270Q", "Acme U2700 (not connected)"]);
});

test("apps to pick: open windows first, then installed apps, each class once", () => {
    const clients = [{ class: "org.gnome.Calculator", title: "Calculator" }, { class: "foot", title: "~" }];
    const apps = [{ id: "org.gnome.Calculator", name: "Calculator" }, { id: "brave-browser", name: "Brave", startupClass: "" },
        { id: "hidden", name: "Calc helper", noDisplay: true }, { id: "galculator", name: "Galculator", startupClass: "Galculator" }];
    assert.deepEqual(R.appChoices("culator", clients, apps), [
        { app: "org.gnome.Calculator", name: "Calculator", open: true },
        { app: "Galculator", name: "Galculator", open: false }]);
    assert.deepEqual(R.appChoices("", clients, apps), []);
});

test("put, remove and the broken ones", () => {
    const a = R.fresh("a");
    const b = R.fresh("b");
    assert.deepEqual(R.put([a], -1, b), [a, b]);
    assert.deepEqual(R.put([a, b], 0, b), [b, b]);
    assert.deepEqual(R.removeAt([a, b], 0), [b]);
    assert.deepEqual(R.broken([a, { app: "" }, "x"]), ["Rule 2: Pick an app", "Rule 3: Not a rule"]);
    assert.deepEqual(R.broken("nope"), []);
});
