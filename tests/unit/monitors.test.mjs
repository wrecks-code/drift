// Unit tests for kit/qs/monitors.js (the "Show on" setting: kit/DriftMonitors.qml and the surfaces).
// Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const ctx = {};
vm.runInNewContext(readFileSync(new URL("../../kit/qs/monitors.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "") +
    "\nthis.X = { MODES, mode, picked, descOf, connected, resolve, showOn, isPicked, missing, toggle, forget, start, singleChoices, singlePick };", ctx);
const M = ctx.X;
const plain = v => JSON.parse(JSON.stringify(v));

// As hyprctl -j monitors gives them (fields the helper reads), not in screen order.
const zenit = { name: "DP-4", description: "Zenit Communications Inc ZEN PZ270Q EXMPLE000002", model: "ZEN PZ270Q", x: 0, y: 0 };
const larkin = { name: "DP-6", description: "Larkin Group Limited L27q-35 EXMPL001", model: "L27q-35", x: 2560, y: 0 };
const mega = { name: "DP-9", description: "MEGA-VIEW TECHNOLOGY CO. LTD. MV27Q28G EXMPLF000003 (DP-9)", model: "MV27Q28G", x: 5120, y: 0 };
const panel = { name: "eDP-1", description: "SMP 0x0001", model: "0x0001", x: 0, y: 1440, disabled: true };
const desk = [mega, larkin, panel, zenit];

const show = (value, monitors, focused) => plain(M.showOn(value, monitors, focused));

test("mode: a list is 'these', 'all' is all, anything else is the focused monitor", () => {
    assert.deepEqual(plain(M.MODES), ["focused", "all", "these"]);
    assert.equal(M.mode("focused"), "focused");
    assert.equal(M.mode("all"), "all");
    assert.equal(M.mode([]), "these");
    assert.equal(M.mode(""), "focused");
    assert.equal(M.mode("DP-6"), "focused");
});

test("connected: enabled ones, left to right, keyed by description without the connector", () => {
    const c = plain(M.connected(desk));
    assert.deepEqual(c.map(m => m.name), ["DP-4", "DP-6", "DP-9"]);
    assert.deepEqual(c.map(m => m.key), ["Zenit Communications Inc ZEN PZ270Q EXMPLE000002", "Larkin Group Limited L27q-35 EXMPL001", "MEGA-VIEW TECHNOLOGY CO. LTD. MV27Q28G EXMPLF000003"]);
    assert.deepEqual(c.map(m => m.label), ["ZEN PZ270Q", "L27q-35", "MV27Q28G"]);
    assert.deepEqual(plain(M.connected(null)), []);
});

test("focused: only the focused monitor", () => {
    assert.deepEqual(show("focused", desk, "DP-6"), ["DP-6"]);
    assert.deepEqual(show("focused", desk, ""), ["DP-4"], "no focused monitor named: the first one");
    assert.deepEqual(show("focused", [], "DP-6"), ["DP-6"], "before Hyprland answered");
});

test("all: every enabled monitor, left to right", () => {
    assert.deepEqual(show("all", desk, "DP-6"), ["DP-4", "DP-6", "DP-9"]);
    assert.deepEqual(show("all", [], "DP-6"), ["DP-6"]);
});

test("these: the picked monitors, matched by description", () => {
    const value = ["MEGA-VIEW TECHNOLOGY CO. LTD. MV27Q28G EXMPLF000003", "Zenit Communications Inc ZEN PZ270Q EXMPLE000002"];
    assert.deepEqual(show(value, desk, "DP-6"), ["DP-4", "DP-9"]);
    assert.deepEqual(show(["desc:Larkin Group Limited L27q-35 EXMPL001"], desk, "DP-4"), ["DP-6"], "Hyprland's desc: prefix");
});

test("these: a model alone or the start of a description still matches (older values)", () => {
    assert.deepEqual(show(["ZEN PZ270Q"], desk, "DP-6"), ["DP-4"]);
    assert.deepEqual(show(["Larkin Group Limited L27q-35"], desk, "DP-4"), ["DP-6"]);
});

test("a renamed connector changes nothing: the dock's DP-6 comes back as DP-10", () => {
    const value = ["Larkin Group Limited L27q-35 EXMPL001"];
    assert.deepEqual(show(value, desk, "DP-4"), ["DP-6"]);
    const renamed = [zenit, { ...larkin, name: "DP-10" }, mega];
    assert.deepEqual(show(value, renamed, "DP-4"), ["DP-10"]);
});

test("two monitors of the same model: told apart by serial, or by position without one", () => {
    const a = { name: "DP-1", description: "Larkin Group Limited L27q-35 AAAA1111", model: "L27q-35", x: 0, y: 0 };
    const b = { name: "DP-2", description: "Larkin Group Limited L27q-35 BBBB2222", model: "L27q-35", x: 2560, y: 0 };
    assert.deepEqual(show(["Larkin Group Limited L27q-35 BBBB2222"], [a, b], "DP-1"), ["DP-2"]);
    assert.deepEqual(show(["L27q-35"], [a, b], "DP-1"), ["DP-1", "DP-2"], "a model alone means both");

    // No serial: identical descriptions, the second from the left is "#2".
    const x = { name: "DP-1", description: "Acme Corp Basic24", model: "Basic24", x: 0, y: 0 };
    const y = { name: "DP-3", description: "Acme Corp Basic24", model: "Basic24", x: 1920, y: 0 };
    const c = plain(M.connected([y, x]));
    assert.deepEqual(c.map(m => [m.name, m.key, m.label]), [["DP-1", "Acme Corp Basic24", "Basic24"], ["DP-3", "Acme Corp Basic24 #2", "Basic24 #2"]]);
    assert.deepEqual(show(["Acme Corp Basic24 #2"], [x, y], "DP-1"), ["DP-3"]);
    assert.deepEqual(show(["Acme Corp Basic24"], [x, y], "DP-3"), ["DP-1"]);
    assert.deepEqual(show(["Acme Corp Basic24 #2"], [x], "DP-1"), ["DP-1"], "the second one gone: the focused one");
});

test("fallback: a stored monitor that is not connected is skipped; none left = the focused one", () => {
    const away = "Umbra Electric Company Umbra G7 EXMPL00007";
    assert.deepEqual(show([away, "Zenit Communications Inc ZEN PZ270Q EXMPLE000002"], desk, "DP-9"), ["DP-4"]);
    assert.deepEqual(show([away], desk, "DP-9"), ["DP-9"]);
    assert.deepEqual(show([], desk, "DP-9"), ["DP-9"], "nothing picked yet");
    assert.deepEqual(show([away], [], ""), [], "nothing known at all");
});

test("row: picked, missing, toggle, forget, start", () => {
    const conn = M.connected(desk);
    const [a, l, g] = conn;
    const away = "Umbra Electric Company Umbra G7 EXMPL00007";
    let v = [away];
    assert.deepEqual(plain(M.missing(v, conn)), [away]);
    v = M.toggle(v, conn, l, true);
    assert.deepEqual(plain(v), [away, l.key]);
    assert.equal(M.isPicked(v, conn, l), true);
    assert.equal(M.isPicked(v, conn, g), false);
    assert.deepEqual(plain(M.toggle(v, conn, l, true)), plain(v), "no duplicate");
    assert.deepEqual(plain(M.toggle(v, conn, l, false)), [away]);
    assert.deepEqual(plain(M.forget(v, away)), [l.key]);
    assert.deepEqual(plain(M.start(conn, "DP-9")), [g.key]);
    assert.deepEqual(plain(M.start(conn, "")), [a.key]);
    assert.deepEqual(plain(M.start([], "DP-9")), []);

    // An older model entry that meant two monitors: switching one off keeps the other by its key.
    const one = { name: "DP-1", description: "Larkin Group Limited L27q-35 AAAA1111", model: "L27q-35", x: 0, y: 0 };
    const two = { name: "DP-2", description: "Larkin Group Limited L27q-35 BBBB2222", model: "L27q-35", x: 2560, y: 0 };
    const c2 = M.connected([one, two]);
    assert.deepEqual(plain(M.toggle(["L27q-35"], c2, c2[0], false)), ["Larkin Group Limited L27q-35 BBBB2222"]);

    // QML hands a delegate a copy of the entry, not the same object.
    assert.equal(M.isPicked([l.key], conn, plain(l)), true);
    assert.deepEqual(plain(M.toggle([l.key], conn, plain(l), false)), []);
});

test("single: one choice per description, the stored value picks one or stays as not connected", () => {
    const conn = M.connected(desk);
    const twin = { name: "DP-7", description: larkin.description, model: larkin.model, x: 7680, y: 0 };
    const choices = plain(M.singleChoices(M.connected(desk.concat([twin]))));
    assert.deepEqual(choices.map(c => c.label), ["ZEN PZ270Q", "L27q-35", "MV27Q28G"]);
    // Two of one model, each with its own serial: they say where they stand.
    const model = (n, x) => ({ name: "DP-" + n, description: "Maker L27q-35 " + n, model: "L27q-35", x: x, y: 0 });
    const labels = list => plain(M.singleChoices(M.connected(list))).map(o => o.label);
    assert.deepEqual(labels([model(1, 2560), model(2, 0)]), ["L27q-35 (left)", "L27q-35 (right)"]);
    assert.deepEqual(labels([model(1, 0), model(2, 2560), model(3, 5120)]), ["L27q-35 (1 from the left)", "L27q-35 (2 from the left)", "L27q-35 (3 from the left)"]);
    const c = M.singleChoices(conn);
    assert.deepEqual(plain(M.singlePick("", c)), { value: "", missing: false });
    assert.deepEqual(plain(M.singlePick(undefined, c)), { value: "", missing: false });
    assert.deepEqual(plain(M.singlePick("desc:Larkin Group Limited L27q-35", c)), { value: "Larkin Group Limited L27q-35 EXMPL001", missing: false });
    assert.deepEqual(plain(M.singlePick("MEGA-VIEW TECHNOLOGY CO. LTD. MV27Q28G EXMPLF000003", c)), { value: "MEGA-VIEW TECHNOLOGY CO. LTD. MV27Q28G EXMPLF000003", missing: false });
    assert.deepEqual(plain(M.singlePick("Acme U2700Q", c)), { value: "Acme U2700Q", missing: true });
});
