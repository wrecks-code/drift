// Unit tests for grouping and the reply field of drift · Notifications (kit/services/notifications.js:
// grouped, buttons, shared). Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import { loadClock } from "./clock-lib.mjs";

const ctx = { Clock: loadClock() };
vm.runInNewContext(readFileSync(new URL("../../kit/services/notifications.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "").replace(/^\.import .*$/gm, "") +
    "\nthis.X = { grouped, buttons, shared, GROUP_FROM };", ctx);
const N = ctx.X;
const plain = v => JSON.parse(JSON.stringify(v));
const rows = [
    { key: "c3", appName: "Chat" },
    { key: "m1", appName: "Mail" },
    { key: "c2", appName: "Chat" },
    { key: "x1", appName: "" },
    { key: "c1", appName: "Chat" },
    { key: "x2", appName: "" }
];

test("grouped: each app's newest leads with a count, the others follow folded away", () => {
    const g = plain(N.grouped(rows, {}, true));
    assert.deepEqual(g.map(r => r.key), ["c3", "c2", "c1", "m1", "x1", "x2"]);
    assert.deepEqual(g.map(r => r.more), [2, 0, 0, 0, 0, 0]);
    assert.deepEqual(g.map(r => r.folded), [false, true, true, false, false, false]);
    assert.ok(g.every(r => !r.open));
});

test("grouped: an open group's others follow its newest right away", () => {
    const g = plain(N.grouped(rows, { Chat: true }, true));
    assert.deepEqual(g.map(r => r.key), ["c3", "c2", "c1", "m1", "x1", "x2"]);
    assert.deepEqual(g.map(r => r.member), [false, true, true, false, false, false]);
    assert.ok(g.every(r => !r.folded));
    assert.equal(g[0].open, true);
    assert.equal(g[0].more, 2);
});

test("grouped: an app with fewer than 3 stays cards of their own, in their places", () => {
    const two = [{ key: "a2", appName: "Mail" }, { key: "b1", appName: "Chat" }, { key: "a1", appName: "Mail" }];
    const g = plain(N.grouped(two, { Mail: true }, true));
    assert.deepEqual(g.map(r => r.key), ["a2", "b1", "a1"]);
    assert.ok(g.every(r => r.more === 0 && !r.member && !r.folded && !r.open));
    assert.equal(N.GROUP_FROM, 3);
});

test("grouped: a lone entry is no group, even if asked open; off keeps every entry as it is", () => {
    assert.equal(plain(N.grouped(rows, { Mail: true }, true)).find(r => r.key === "m1").open, false);
    const off = plain(N.grouped(rows, { Chat: true }, false));
    assert.deepEqual(off.map(r => r.key), rows.map(r => r.key));
    assert.ok(off.every(r => r.more === 0 && !r.member && !r.folded));
    assert.deepEqual(plain(N.grouped([], {}, true)), []);
});

test("the reply action is the field's, not a button; the bar learns whether it can reply", () => {
    const acts = [{ id: "default", text: "Open" }, { id: "inline-reply", text: "Reply" }, { id: "mute", text: "Mute" }];
    assert.deepEqual(plain(N.buttons(acts)).map(a => a.id), ["mute"]);
    const e = { key: "k", time: 1, appName: "Chat", summary: "s", body: "", urgency: 1, live: true, canReply: true, replyHint: "Message Anna" };
    assert.equal(N.shared(e).canReply, true);
    assert.equal(N.shared(e).replyHint, "Message Anna");
    assert.equal(N.shared(Object.assign({}, e, { live: false })).canReply, false, "closed by the app: no reply");
});
