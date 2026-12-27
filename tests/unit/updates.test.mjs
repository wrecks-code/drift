// Unit tests for parts/updates/updates.js: Settings → Updates's words for drift update, deps, doctor.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import { loadDuration } from "./clock-lib.mjs";

const ctx = { Dur: loadDuration() };
vm.runInNewContext(readFileSync(new URL("../../parts/updates/updates.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "").replace(/^\.import .*$/gm, "")
    + "\nthis.U = { parse, ago, changes, following, since, headline, statusIcon, statusLine, progress, unfinished, failed, subtitle, planned, rows, testing, updateArgs, action, untestedNote, sortDeps, health, sysHeadline, sysChecked, sysRows, sysRestart, syncHeadline, syncLine, syncConflicts, fixText, fixArgv, aboutRows, aboutText };", ctx);
const U = ctx.U;
const ev = (step, state, text = "") => JSON.stringify({ step, title: step.toUpperCase(), state, text });

test("ago", () => {
    assert.equal(U.ago(0, 100), "never");
    assert.equal(U.ago(1000, 1030), "just now");
    assert.equal(U.ago(1000, 1000 + 5 * 60), "5 min ago");
    assert.equal(U.ago(1000, 1000 + 3 * 3600), "3 h ago");
    assert.equal(U.ago(1000, 1000 + 86400), "1 day ago");
    assert.equal(U.ago(1000, 1000 + 3 * 86400), "3 days ago");
});

test("what the checkout follows", () => {
    assert.equal(U.following({ pinned: "v0.4.0", branch: "" }), "Pinned to v0.4.0");
    assert.equal(U.following({ pinned: "", branch: "main", upstream: "origin/main" }), "Branch main, following origin/main");
    assert.equal(U.following({ pinned: "", branch: "main", upstream: "origin/main", releases: true }), "Branch main, following the releases on origin/main");
    assert.equal(U.following(null), "");
});

test("the one status at the top: its words, icon and line", () => {
    const at = 1000, now = 1300, here = { version: "2026.12.14", checked: at, behind: 0 };
    const all = (info, updating, steps) => [U.headline(info, updating, steps), U.statusIcon(info, updating, steps), U.statusLine(info, updating, now)];
    assert.deepEqual(all(null, false, []), ["Looking…", "help", ""]);
    assert.deepEqual(all(here, false, []), ["Up to date", "check_circle", "Drift 2026.12.14  ·  checked 5 min ago"]);
    const next = Object.assign({}, here, { behind: 5, entries: [{}, {}], targetVersion: "2026.12.15" });
    assert.deepEqual(all(next, false, []), ["Update available", "new_releases", "Drift 2026.12.14 to 2026.12.15  ·  2 changes"]);
    assert.equal(U.statusLine(Object.assign({}, next, { behind: 1, entries: [] }), false, now), "Drift 2026.12.14 to 2026.12.15  ·  1 change");
    assert.deepEqual(all(next, true, [{ step: "test", state: "running" }]).slice(0, 2), ["Testing the new version…", "progress_activity"]);
    assert.equal(U.headline(next, true, [{ step: "pull", state: "running" }]), "Updating…");
    assert.equal(U.statusIcon(next, false, [{ step: "test", state: "failed" }]), "error");
    assert.deepEqual(all(Object.assign({}, here, { resume: true }), false, []), ["The last update stopped before it finished", "error", "Drift 2026.12.14  ·  Finish runs the steps that are left"]);
});

test("since: the changes after the release, muted, and what is not released", () => {
    assert.equal(U.since(null), "");
    assert.equal(U.since({ version: "2026.12.14.3", since: 0, unreleased: 0 }), "");
    assert.equal(U.since({ version: "2026.12.14.3", since: 4 }), "+4 changes after 2026.12.14.3");
    assert.equal(U.since({ version: "2026.12.14", since: 1, unreleased: 2 }), "+1 change after 2026.12.14, 2 not released yet");
});

test("the step log: one row per step, its last state, the reason kept while it runs", () => {
    const rows = U.progress([ev("fetch", "running"), ev("fetch", "ok", "1 new"), ev("reload", "running", "kit/X.qml"), ""].join("\n"));
    assert.deepEqual(JSON.parse(JSON.stringify(rows.map(r => [r.step, r.state, r.text]))), [["fetch", "ok", "1 new"], ["reload", "running", "kit/X.qml"]]);
    assert.equal(U.unfinished(rows), true);
    assert.equal(U.subtitle(rows[1]), "Running  ·  kit/X.qml");
    const done = U.progress([ev("reload", "running", "kit/X.qml"), ev("reload", "failed", "boom")].join("\n"));
    assert.equal(U.unfinished(done), false);
    assert.equal(U.failed(done).text, "boom");
    assert.equal(U.subtitle(done[0]), "Failed  ·  boom");
});

test("a crash's traceback becomes a failed row", () => {
    const rows = U.progress(ev("fetch", "running") + "\nTraceback (most recent call last):\nValueError: x\n");
    assert.equal(rows.at(-1).state, "failed");
    assert.match(rows.at(-1).text, /ValueError: x/);
});

test("planned steps", () => {
    const rows = U.planned({ steps: [{ id: "reload", title: "Reload", why: "kit/a.qml" }, { id: "doctor", title: "Health check", why: "always" }] });
    assert.deepEqual(rows.map(r => U.subtitle(r)), ["Will run  ·  because of kit/a.qml", "Will run"]);
});

test("the programs step names its packages", () => {
    const rows = U.planned({ steps: [
        { id: "deps", title: "Programs", why: "deps.json", packages: ["a-pkg", "b-pkg"], byHand: ["grimblast"] },
        { id: "deps", title: "Programs", why: "deps.json", packages: [], byHand: [] }] });
    assert.deepEqual(rows.map(r => U.subtitle(r)), [
        "Will run  ·  because of deps.json  ·  installs a-pkg, b-pkg  ·  by hand: grimblast",
        "Will run  ·  because of deps.json  ·  nothing to install"]);
});

test("missing dependencies first", () => {
    assert.deepEqual(U.sortDeps([{ id: "b", installed: true }, { id: "c", installed: false }, { id: "a", installed: true }]).map(d => d.id), ["c", "a", "b"]);
});

test("health in words", () => {
    assert.equal(U.health(null), "Not checked yet");
    assert.equal(U.health(U.parse("")), "Not checked yet");
    assert.equal(U.health({ fails: 0, warns: 0 }), "Healthy");
    assert.equal(U.health({ fails: 1, warns: 2 }), "1 failure, 2 warnings");
});

test("a failed update keeps its reason on the page until the next one", () => {
    const info = { behind: 2, steps: [{ id: "doctor", title: "Health check", why: "always" }] };
    const refused = U.progress([ev("fetch", "running"), ev("fetch", "ok", "2 new"), ev("test", "running", "v1"), ev("test", "failed", "unit  ·  /x/daily-test.log")].join("\n"));
    // Still behind after it: the failed row stays, word and icon first.
    const shown = U.rows(refused, info, false);
    assert.equal(shown.at(-1).step, "test");
    assert.equal(U.subtitle(shown.at(-1)), "Failed  ·  unit  ·  /x/daily-test.log");
    // A run that went well and is still behind (a new commit since): the steps it would run.
    const ok = U.progress([ev("fetch", "ok"), ev("doctor", "ok")].join("\n"));
    assert.deepEqual(U.rows(ok, info, false).map(r => r.state), ["planned"]);
    assert.equal(U.rows(ok, { behind: 0 }, false), ok);
    assert.deepEqual(U.rows([], info, false).map(r => r.state), ["planned"]);
    const running = U.progress(ev("test", "running", "12 passed"));
    assert.equal(U.rows(running, info, true), running);
});

test("untested new code: Test and update, with the full test first", () => {
    const untested = { behind: 2, untested: true, testFailed: [] };
    assert.equal(U.action(untested, false, []), "Test and update");
    assert.deepEqual(Array.from(U.updateArgs(untested)), ["update", "--json", "--test"]);
    assert.deepEqual(Array.from(U.updateArgs({ behind: 2, untested: false })), ["update", "--json"]);
    assert.deepEqual(Array.from(U.updateArgs({ behind: 2, root: ["sudo apt-get install -y a b"] })), ["update", "--json", "--allow=sudo apt-get install -y a b"], "only what the page showed");
    assert.equal(U.action({ behind: 2 }, false, []), "Update");
    assert.equal(U.action({ behind: 0, resume: true }, false, []), "Finish");
    assert.equal(U.action(untested, true, U.progress(ev("test", "running"))), "Testing…");
    assert.equal(U.action(untested, true, U.progress(ev("test", "ok") + "\n" + ev("pull", "running"))), "Updating…");
    assert.equal(U.untestedNote(untested).text, "Not tested on this machine");
    assert.deepEqual({ ...U.untestedNote({ ...untested, testFailed: ["unit", "bar"] }) }, { icon: "error", text: "Tests failed: unit, bar" });
    assert.equal(U.untestedNote({ behind: 2, untested: false }), null);
    assert.equal(U.untestedNote(null), null);
});

test("system updates: headline, when it last worked, a row per source that is there", () => {
    assert.equal(U.sysHeadline(null), "Not counted yet");
    assert.equal(U.sysHeadline({ checked: 10, total: 0 }), "Up to date");
    assert.equal(U.sysHeadline({ checked: 10, total: 1 }), "1 update waiting");
    assert.equal(U.sysHeadline({ checked: 10, total: 75 }), "75 updates waiting");
    const now = 1000 + 3 * 3600;
    assert.equal(U.sysChecked({ checked: now, ok: now }, now), "checked just now");
    assert.equal(U.sysChecked({ checked: now, ok: 1000 }, now), "checked just now  ·  last worked 3 h ago");
    assert.equal(U.sysChecked({ checked: now, ok: 0 }, now), "checked just now  ·  never worked");
    const st = {
        checked: now, ok: 1000, total: 69,
        packages: { tool: "apt", count: 65, names: ["a", "b", "c", "d", "e", "f", "g"], asOf: now - 86400, ok: now, error: "" },
        flatpak: { count: 4, ok: 1000, error: "Unable to load summary" },
        firmware: { count: 0, names: [], ok: now, error: "" },
        restart: { needed: true, why: "linux-base" }
    };
    const rows = U.sysRows(st, now);
    assert.deepEqual(Array.from(rows, r => r.title), ["Packages (apt)", "Flatpak apps", "Firmware"]);
    assert.equal(rows[0].text, "65 updates  ·  lists from 1 day ago  ·  a, b, c, d, e, f …");
    assert.equal(rows[1].text, "Failed: Unable to load summary  ·  4 updates as of 3 h ago");
    assert.equal(rows[1].icon, "error");
    assert.equal(rows[2].text, "Up to date");
    assert.deepEqual(Array.from(rows, r => r.waiting || r.failed), [true, true, false], "the page leaves out what has nothing waiting");
    assert.equal(rows[2].icon, "check_circle");
    // A source whose program is missing has no row; one that never worked says only why.
    assert.deepEqual(Array.from(U.sysRows({ packages: { tool: "pacman", error: "no network", ok: 0 }, flatpak: null }, now), r => r.text), ["Failed: no network"]);
    // Flatpak: the apps by name, runtimes as a count; a state from before (refs) the same way.
    const fp = f => U.sysRows({ flatpak: Object.assign({ count: 4, ok: now, error: "" }, f) }, now)[0].text;
    assert.equal(fp({ names: ["MarkText", "Frog", "Jellyfin Desktop"], runtimes: 1 }), "4 updates  ·  MarkText, Frog, Jellyfin Desktop and 1 runtime");
    assert.equal(fp({ names: ["app/com.github.marktext.marktext/x86_64/stable", "app/com.github.tenderowl.frog/x86_64/stable", "app/org.jellyfin.JellyfinDesktop/x86_64/stable", "runtime/org.freedesktop.Platform/x86_64/25.08"] }), "4 updates  ·  marktext, frog, JellyfinDesktop and 1 runtime");
    assert.equal(fp({ names: [], runtimes: 2 }), "4 updates  ·  2 runtimes");
    assert.equal(U.sysRestart(st), "Restart needed: linux-base");
    assert.equal(U.sysRestart({ restart: { needed: false } }), null);
});

test("a doctor problem's fix: shown as typed, run through drift or the password dialog", () => {
    assert.equal(U.fixText({ argv: ["drift", "install"], root: false }), "drift install");
    assert.equal(U.fixText({ argv: ["sh", "-c", "a && b"], root: false }), "sh -c 'a && b'");
    assert.equal(U.fixText({ argv: ["systemctl", "start", "bluetooth"], root: true }), "sudo systemctl start bluetooth");
    assert.equal(U.fixText({ argv: ["drift", "setup", "--yes"], root: true }), "drift setup --yes");
    assert.equal(U.fixText(undefined), "");
    assert.deepEqual([...U.fixArgv({ argv: ["drift", "migrate"], root: false }, "/bin/drift")], ["/bin/drift", "migrate"]);
    assert.deepEqual([...U.fixArgv({ argv: ["systemctl", "start", "bluetooth"], root: true }, "d")], ["pkexec", "systemctl", "start", "bluetooth"]);
    assert.deepEqual([...U.fixArgv({ argv: ["systemctl", "--user", "restart", "x"], root: false }, "d")], ["systemctl", "--user", "restart", "x"]);
});

test("the About card lists what the machine runs, and copies it as text", () => {
    const info = { computer: "Lenovo Example 14 X1", system: "Ubuntu 26.04.1 LTS", kernel: "7.0.0-48-generic", hyprland: "0.56.2",
                   quickshell: "0.3.2", qt: "6.10.2", drift: "2026.12.19.5 (+38)", commit: "0a892c96" };
    assert.deepEqual(JSON.parse(JSON.stringify(U.aboutRows(info))).map(r => r.label),
                     ["Computer", "System", "Kernel", "Hyprland", "Quickshell", "Qt", "Drift", "Commit"]);
    assert.equal(U.aboutText(info).split("\n")[0], "Computer: Lenovo Example 14 X1");
    assert.equal(U.aboutText(info).split("\n").length, 8);
    assert.equal(U.aboutRows(null).length, 0, "not answered yet");
});

test("settings sync between machines: headline, line, conflicts", () => {
    const now = 100000;
    assert.equal(U.syncHeadline(null), "Not set up");
    assert.equal(U.syncHeadline({ setUp: true }), "Not synced yet");
    assert.equal(U.syncHeadline({ setUp: true, at: now }), "Shared with your other machines");
    assert.equal(U.syncHeadline({ setUp: true, at: now, problem: "could not fetch: offline" }), "Last sync failed");
    assert.match(U.syncLine({ setUp: false }, now), /settings sync --setup/);
    assert.equal(U.syncLine({ setUp: true, at: now - 300, problem: "could not fetch: offline" }, now), "synced 5 min ago  ·  could not fetch: offline");
    const rows = U.syncConflicts({ conflicts: [{ key: "driftHypr.gapsOut", mine: 15, theirs: 14, kept: "mine", from: "pc" }, { key: "driftStyle.font", mine: "Inter", theirs: null, kept: "theirs" }] });
    assert.equal(rows.length, 2);
    assert.equal(rows[0].text, "Changed on both machines: kept 15, the other was 14 (from pc)");
    assert.equal(rows[1].text, "Changed on both machines: kept the default, the other was \u201cInter\u201d");
});
