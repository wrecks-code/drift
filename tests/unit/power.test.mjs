// Unit tests for kit/qs/power.js: what a failed power action says, which windows a log out asks to
// close and how, the power key inhibitor, and what blocks an action before the click.
// Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const ctx = {};
vm.runInNewContext(readFileSync(new URL("../../kit/qs/power.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "")
    + "\nthis.M = { ACTIONS, POWER_KEY_INHIBITOR, INHIBITORS, blockers, blockedBy, command, closeTargets, closeCommand, stillOpenLine, failure };", ctx);
const P = ctx.M;
// Arrays made inside the vm have another Array prototype: compare plain copies.
const plain = v => JSON.parse(JSON.stringify(v));
const action = id => P.ACTIONS.find(a => a.id === id);
const body = (id, text, code = 1) => P.failure(action(id), code, text).body;

test("failure: logind names what blocks it, every inhibitor", () => {
    const one = 'Operation inhibited by "Software Updater" (PID 1234 "unattended-upgr", user root), reason is "Installing updates".\nPlease retry operation after closing inhibitors and logging out other users.';
    assert.equal(P.failure(action("poweroff"), 1, one).title, "Could not power off");
    assert.equal(body("poweroff", one), "Blocked by Software Updater (Installing updates).");
    const two = 'Call to Reboot failed: Operation inhibited by "A" (PID 1 "a", user x), reason is "one".\nOperation inhibited by "B" (PID 2 "b", user y), reason is "".';
    assert.equal(body("reboot", two), "Blocked by A (one), B.");
});

test("failure: polkit only says no", () => {
    for (const t of ["Call to PowerOff failed: Access denied", "Failed to reboot system via logind: Interactive authentication required.", "Not authorized"])
        assert.equal(body("poweroff", t), "Not allowed: the system's policy (polkit) refused it.", t);
    assert.equal(body("reboot", "User bob is logged in on tty2.\nCall to Reboot failed: Access denied"), "Another user is logged in, and the system did not allow it.");
});

test("failure: anything else is the command's own first line, or its exit code", () => {
    assert.equal(body("suspend", "Call to Suspend failed: sleep verb \"suspend\" not supported"), "Sleep verb \"suspend\" not supported");
    assert.equal(body("lock", "\n  Could not lock session: no such session\n"), "Could not lock session: no such session");
    assert.equal(body("poweroff", "", 3), "systemctl stopped with code 3.");
    assert.equal(body("lock", ""), "drift-lock stopped with code 1.");
    assert.equal(body("lock", "The lock screen (hyprlock) did not start.\n"), "The lock screen (hyprlock) did not start.");
    assert.equal(P.failure(action("logout"), 1, "").title, "Could not log out");
});

test("lock runs drift-lock where `drift install` links it, not logind alone", () => {
    // ~/.local/bin is not on the session's PATH; with Screen & Sleep off nothing answers logind.
    assert.deepEqual(plain(action("lock").cmd), ["sh", "-c", 'exec "$HOME/.local/bin/drift-lock"']);
});

test("log out asks the windows first, nothing else does", () => {
    assert.deepEqual(plain(P.ACTIONS.filter(a => a.closeFirst).map(a => a.id)), ["logout"]);
    // It still ends the session the way it always did: Hyprland's exit runs `drift-session stop`.
    assert.deepEqual(plain(action("logout").cmd), ["hyprctl", "dispatch", "hl.dsp.exit()"]);
});

test("closeTargets: every window with an address, by title, then class", () => {
    const t = P.closeTargets([
        { address: "0x55d0a1", title: "Notes", class: "gedit" },
        { address: "0xABC", title: "", class: "foot" },
        { address: "0x1", title: "", class: "" },
        { address: "nonsense; rm -rf ~", title: "x" },
        { title: "no address" },
        null,
    ]);
    assert.deepEqual(plain(t.map(w => [w.address, w.name])), [["0x55d0a1", "Notes"], ["0xABC", "foot"], ["0x1", "A window"]]);
    assert.deepEqual(plain(P.closeTargets(undefined)), []);
});

test("closeCommand: one close request per window, addresses as arguments", () => {
    const c = P.closeCommand([{ address: "0x1a" }, { address: "0x2b" }]);
    assert.deepEqual(plain(c.slice(0, 2)), ["sh", "-c"]);
    assert.deepEqual(plain(c.slice(3)), ["sh", "0x1a", "0x2b"]);
    assert.match(c[2], /^hyprctl eval "if drift and drift\.pick_up_hold then drift\.pick_up_hold\(\) end" >\/dev\/null; for a;/);
    assert.match(c[2], /hyprctl dispatch "hl\.dsp\.window\.close\(\{ window = \\"address:\$a\\" \}\)"/);
});

test("stillOpenLine: short enough for one line", () => {
    const w = n => Array.from({ length: n }, (_, i) => ({ name: "W" + (i + 1) }));
    assert.equal(P.stillOpenLine(w(0)), "");
    assert.equal(P.stillOpenLine(w(1)), "W1");
    assert.equal(P.stillOpenLine(w(3)), "W1, W2 and W3");
    assert.equal(P.stillOpenLine(w(5)), "W1, W2, W3 and 2 more");
});

test("the power key inhibitor blocks only the power key and holds until stopped", () => {
    const c = P.POWER_KEY_INHIBITOR;
    assert.equal(c[0], "systemd-inhibit");
    assert.ok(c.includes("--what=handle-power-key") && c.includes("--mode=block"));
    assert.deepEqual(plain(c.slice(-2)), ["sleep", "infinity"]);
});

test("blockers: only block locks, by kind, never Drift's own", () => {
    const json = JSON.stringify({ type: "a(ssssuu)", data: [[
        ["shutdown:sleep", "Software Updater", "Installing updates", "block", 0, 12],
        ["shutdown", "Brasero", "", "block", 1000, 20],
        ["sleep", "UPower", "Pause device polling", "delay", 0, 13],
        ["handle-power-key", "Drift", "Drift's power menu handles the power key", "block", 1000, 14],
        ["shutdown", "Drift", "something of Drift's", "block", 1000, 15],
        ["shutdown", "Software Updater", "Installing updates", "block", 0, 16]
    ]] });
    const b = P.blockers(json);
    assert.deepEqual(plain(b), { shutdown: ["Software Updater (Installing updates)", "Brasero"], sleep: ["Software Updater (Installing updates)"] });
    assert.deepEqual(plain(P.blockedBy(action("poweroff"), b)), ["Software Updater (Installing updates)", "Brasero"]);
    assert.deepEqual(plain(P.blockedBy(action("suspend"), b)), ["Software Updater (Installing updates)"]);
    for (const id of ["lock", "logout"])
        assert.deepEqual(plain(P.blockedBy(action(id), b)), [], id);
});

test("blockers: an answer that is not JSON blocks nothing", () => {
    for (const text of ["", "Failed to connect to bus", "{}", '{"data":[]}'])
        assert.deepEqual(plain(P.blockers(text)), { shutdown: [], sleep: [] }, text);
    assert.equal(P.INHIBITORS[0], "busctl");
    assert.ok(P.INHIBITORS.includes("--system") && P.INHIBITORS.includes("ListInhibitors"));
});

test("command: anyway goes past the inhibitors, only where logind checks them", () => {
    assert.deepEqual(plain(P.command(action("poweroff"), false)), ["systemctl", "poweroff"]);
    assert.deepEqual(plain(P.command(action("poweroff"), true)), ["systemctl", "poweroff", "--check-inhibitors=no"]);
    assert.deepEqual(plain(P.command(action("suspend"), true)), ["systemctl", "suspend", "--check-inhibitors=no"]);
    assert.deepEqual(plain(P.command(action("logout"), true)), plain(action("logout").cmd));
});
