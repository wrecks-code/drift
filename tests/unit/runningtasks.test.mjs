// parts/runningTasks/tasks.js: the order, the pill's sign, the window a click goes to.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const ctx = {};
vm.runInNewContext(readFileSync(new URL("../../parts/runningTasks/tasks.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "") + "\nthis.T = { parse, finished, listed, sign, merged, line, since, windowOf };", ctx);
const T = ctx.T;
const MIN = 60000;
const task = (id, state, since, changed = since) => ({ id, title: id, state, since, changed });
const same = (a, b) => assert.equal(JSON.stringify(a), JSON.stringify(b));

test("a broken or empty file is no tasks", () => {
    for (const text of ["", "{", "{}", "null", '{"tasks": 3}', '{"tasks": [null, {"id": "a", "state": "odd"}]}'])
        same(T.parse(text), []);
    same(T.parse('{"tasks": [{"id": "a", "state": "done"}]}').map(t => t.id), ["a"]);
});

test("waiting first, then running, then finished", () => {
    const now = 100 * MIN;
    const tasks = [task("d1", "done", 0, 90 * MIN), task("r2", "running", 50 * MIN), task("w2", "waiting", 0, 95 * MIN), task("f", "failed", 0, 98 * MIN), task("r1", "running", 10 * MIN), task("w1", "waiting", 5, 80 * MIN), task("old", "done", 0, 60 * MIN)];
    same(T.listed(tasks, now, 30).map(t => t.id), ["w1", "w2", "r1", "r2", "f", "d1"]);
    same(T.listed(tasks, now, 0).map(t => t.id), ["w1", "w2", "r1", "r2", "f", "d1", "old"]);
    same(T.listed(undefined, now, 30), []);
});

test("the pill's numbers: waiting, finished, running", () => {
    const of = (...states) => T.sign(states.map((s, i) => task(String(i), s, 0)), true);
    assert.equal(of(), null);
    same(of("running", "running"), { waiting: 0, done: 0, running: 2, failed: false });
    same(of("done", "failed", "waiting", "running", "waiting"), { waiting: 2, done: 2, running: 1, failed: true });
    assert.equal(T.sign([task("a", "running", 0)], false), null);
    assert.equal(T.sign([task("a", "running", 0), task("b", "waiting", 0)], false).running, 0);
});

test("sessions beside tasks: once each, and a finished one clicked away stays away", () => {
    const sessions = [task("s1", "done", 5), task("s2", "running", 6), task("both", "waiting", 7)];
    const ids = dismissed => T.merged([task("a", "running", 1), task("both", "running", 1)], sessions, dismissed).map(t => t.id + ":" + t.state);
    same(ids({}), ["a:running", "s1:done", "s2:running", "both:waiting"]);
    same(ids({ s1: 5, s2: 6 }), ["a:running", "s2:running", "both:waiting"]);
    assert.equal(ids({ s1: 4 }).length, 4, "finished again since");
});

test("the profile is named only while two are listed", () => {
    const one = { state: "done", profile: "Work" }, other = { state: "running", profile: "" };
    assert.equal(T.line(one, [one, other]), "Finished \u00b7 Work");
    assert.equal(T.line(other, [one, other]), "Running");
    assert.equal(T.line(one, [one, { state: "running" }]), "Finished");
});

test("a row's time: running since the start, else since the change", () => {
    assert.equal(T.since(task("a", "running", 1, 5)), 1);
    assert.equal(T.since(task("a", "waiting", 1, 5)), 5);
});

test("the window: the one it was started in, else the nearest ancestor's", () => {
    const clients = [{ address: "0xa", pid: 30, focusHistoryID: 2 }, { address: "0xb", pid: 30, focusHistoryID: 1 }, { address: "0xc", pid: 40, focusHistoryID: 0 }, { address: "0xd", pid: 20, hidden: true }];
    const at = (chain, window = "") => T.windowOf({ chain, window }, clients)?.address;
    assert.equal(at([10, 30, 40], "0xa"), "0xa");
    assert.equal(at([10, 30, 40]), "0xb");
    assert.equal(at([10, 30, 40], "0xgone"), "0xb");
    assert.equal(at([10, 40], "0xa"), "0xc", "a window of another program (an address used again)");
    assert.equal(at([20]), undefined);
    assert.equal(T.windowOf({ chain: [30] }, undefined), null);
});
