// Unit tests for parts/updateNews/news.js, what drift · Update News says. Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const ctx = {};
vm.runInNewContext(readFileSync(new URL("../../parts/updateNews/news.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "") + "\nthis.N = { unread, fresh, sign, reason, rebootPending, systemPending, pillCount, systemRestart, systemLine, systemTitle };", ctx);
const N = ctx.N;
const news = { items: [{ time: "2026-12-05T10:00:00Z" }, { time: "2026-11-20T10:00:00Z" }], attention: [{ text: "x" }], rebootRecommendedAt: "2026-12-05T09:00:00Z" };

test("unread: attention always, news only since last opened", () => {
    assert.equal(N.unread(news, Date.parse("2026-11-30"), false), 2);
    assert.equal(N.unread(news, Date.parse("2026-11-30"), true), 1);
    assert.equal(N.unread(null, 0, false), 0);
});

test("rebootPending: only for a recommendation after this boot, and only with the hint on", () => {
    assert.equal(N.rebootPending(news, Date.parse("2026-12-01"), true), true);
    assert.equal(N.rebootPending(news, Date.parse("2026-12-06"), true), false);
    assert.equal(N.rebootPending(news, Date.parse("2026-12-01"), false), false);
    assert.equal(N.rebootPending(news, 0, true), false);
});

test("fresh: the news since the popout was last open", () => {
    assert.deepEqual(N.fresh(news, Date.parse("2026-11-30")).map(i => i.time), ["2026-12-05T10:00:00Z"]);
    assert.equal(N.fresh(news, Date.parse("2026-12-06")).length, 0);
    assert.equal(N.fresh(null, 0).length, 0);
});

test("the pill's sign: one, a restart before a step by hand before the updates", () => {
    assert.equal(N.sign(true, 1, 21), "restart");
    assert.equal(N.sign(false, 1, 21), "attention");
    assert.equal(N.sign(false, 0, 21), "box");
    assert.equal(N.sign(false, 0, 0), "");
});

test("reason: a line of its own, without what stands in brackets behind it", () => {
    assert.equal(N.reason("a new kernel is installed (running 7.4.0-1-cachyos)"), "A new kernel is installed");
    assert.equal(N.reason("Kernel 7.4.0-6  ·  systemd 263"), "Kernel 7.4.0-6  ·  systemd 263");
    assert.equal(N.reason(undefined), "");
});

test("system updates: the count, a restart only from a count after this boot, the line", () => {
    const sys = { checked: 2000, total: 75, packages: { count: 65 }, flatpak: { count: 9 }, firmware: { count: 1 }, restart: { needed: true } };
    assert.equal(N.systemPending(sys, true), 75);
    assert.equal(N.systemPending(sys, false), 0);
    assert.equal(N.systemPending(null, true), 0);
    assert.equal(N.systemRestart(sys, 1000 * 1000, true), true);
    assert.equal(N.systemRestart(sys, 3000 * 1000, true), false);
    assert.equal(N.systemRestart(sys, 1000 * 1000, false), false);
    assert.equal(N.systemRestart(sys, 0, true), false);
    assert.equal(N.systemLine(sys), "65 packages  ·  9 Flatpak  ·  1 firmware");
    assert.equal(N.systemLine({ packages: { count: 1 }, flatpak: null }), "1 package");
    assert.equal(N.systemLine({ packages: { count: 0 } }), "no updates");
    assert.equal(N.systemTitle(1), "1 update waiting");
    assert.equal(N.systemTitle(3), "3 updates waiting");
});

test("only decisions: the pill leaves out the pending system updates, the popout keeps them", () => {
    const sys = { total: 75 };
    const pending = N.systemPending(sys, true);
    assert.equal(pending, 75, "the popout's line does not depend on the trigger");
    assert.equal(N.pillCount(N.unread(news, Infinity, true), pending, true), 1, "only the attention item");
    assert.equal(N.pillCount(N.unread({}, 0, true), pending, true), 0, "nothing to decide: no pill");
    assert.equal(N.pillCount(N.unread(news, Infinity, false), pending, false), 76, "everything new: both");
});
