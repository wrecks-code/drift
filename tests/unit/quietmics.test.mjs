// Unit tests for parts/sound/quietMics.js: apps go silent while another one records, and only the
// mutes of this rule are taken back. Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const ctx = {};
vm.runInNewContext(readFileSync(new URL("../../parts/sound/quietMics.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "") + "\nthis.Q = { step, settled, remember, rows, withRole, silenced, KEPT };", ctx);
const Q = ctx.Q;
const plain = v => JSON.parse(JSON.stringify(v));

const RULES = [{ key: "dictation", name: "Dictation", role: "leads" }, { key: "chat", name: "Chat", role: "quiet" }];
const app = (key, muted = false) => ({ key, name: key, muted });

// Steps the rule over what records and applies it, as QuietMics.qml does; WirePlumber's memory of
// an app's mute included.
function world() {
    const w = { ours: [], muted: {}, on: [] };
    w.go = (...keys) => {
        w.on = keys;
        const r = Q.step(w.ours, keys.map(k => app(k, !!w.muted[k])), RULES);
        w.ours = plain(r.ours);
        r.mute.forEach(k => w.muted[k] = true);
        r.unmute.forEach(k => w.muted[k] = false);
        return w;
    };
    w.settle = () => {
        w.ours = plain(Q.settled(w.ours, w.on.map(k => app(k, !!w.muted[k])), RULES));
        return w;
    };
    return w;
}

test("the call goes silent while the other app records, and comes back", () => {
    const w = world().go("chat");
    assert.ok(!w.muted.chat);
    w.go("chat", "dictation");
    assert.ok(w.muted.chat && !w.muted.dictation);
    w.go("chat");
    assert.ok(!w.muted.chat);
    assert.deepEqual(w.settle().ours, []);
});

test("a microphone muted by hand stays muted", () => {
    const w = world();
    w.muted.chat = true;
    w.go("chat", "dictation").go("chat");
    assert.ok(w.muted.chat);
});

test("a call left while silent is not silent the next time", () => {
    const w = world().go("chat", "dictation").go("dictation").go();
    assert.ok(w.muted.chat);
    // The new stream shows unmuted first, then WirePlumber's remembered mute arrives.
    w.muted.chat = false;
    w.go("chat");
    w.muted.chat = true;
    w.go("chat");
    assert.ok(!w.muted.chat);
    assert.deepEqual(w.settle().ours, []);
});

test("what is silent right now is still ours after a while", () => {
    assert.deepEqual(world().go("chat", "dictation").settle().ours, ["chat"]);
    assert.deepEqual(world().go("chat", "dictation").go().settle().ours, ["chat"]);
});

test("a call that starts meanwhile goes silent too, other apps never", () => {
    const w = world().go("dictation").go("dictation", "chat", "recorder");
    assert.ok(w.muted.chat && !w.muted.recorder);
});

test("without rules nothing is touched", () => {
    assert.deepEqual(plain(Q.step([], [app("chat"), app("dictation")], [])), { ours: [], mute: [], unmute: [] });
});

test("taking the rule out while silent brings the microphone back", () => {
    assert.deepEqual(plain(Q.step(["chat"], [app("chat", true), app("dictation")], [])), { ours: ["chat"], mute: [], unmute: ["chat"] });
});

test("rows: rules first, then every app seen, once", () => {
    const known = plain(Q.remember([{ key: "chat", name: "Chat" }], [app("zoo"), app("chat")]));
    assert.deepEqual(known.map(k => k.key), ["zoo", "chat"]);
    assert.deepEqual(plain(Q.rows(RULES, known, [app("beta")])).map(r => r.key + ":" + r.role), ["dictation:leads", "chat:quiet", "beta:", "zoo:"]);
    assert.equal(Q.remember(known, [app("chat")]), known);
});

test("picking a role adds, changes and removes the rule", () => {
    const row = { key: "zoo", name: "Zoo" };
    const added = Q.withRole(RULES, row, "quiet");
    assert.equal(added.length, 3);
    assert.equal(Q.withRole(added, row, "leads")[2].role, "leads");
    assert.deepEqual(plain(Q.withRole(added, row, "")), RULES);
});

test("silenced: the quiet apps that record while a leading one does", () => {
    assert.deepEqual(plain(Q.silenced([app("dictation"), app("chat"), app("zoo")], RULES)).map(a => a.key), ["chat"]);
    assert.deepEqual(plain(Q.silenced([app("chat")], RULES)), []);
});
