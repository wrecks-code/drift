// Unit tests for kit/launch: the command line Launch.app() runs, and (where there is a systemd
// user manager and Quickshell) that what it starts really lands in its own scope.
// Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, existsSync, mkdtempSync, writeFileSync, symlinkSync, rmSync } from "node:fs";
import { execFileSync, spawnSync } from "node:child_process";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import vm from "node:vm";

const kit = new URL("../../kit/launch/", import.meta.url);
const ctx = {};
vm.runInNewContext(readFileSync(new URL("launch.js", kit), "utf8").replace(/^\.pragma library\s*$/m, "") + "\nthis.L = { unitName, command, supportsNoExpand, watched, label, failure, WATCH };", ctx);
const L = ctx.L;
// Arrays from the vm context have a foreign prototype.
const command = (...a) => JSON.parse(JSON.stringify(L.command(...a)));

const head = unit => ["systemd-run", "--user", "--scope", "--quiet", "--collect", "--expand-environment=no", "--slice=app.slice", "--unit=" + unit, "--"];

test("unit name: app-drift-<app>-<rand>.scope, only safe characters", () => {
    assert.equal(L.unitName("firefox.desktop", "ab12"), "app-drift-firefox-ab12.scope");
    assert.equal(L.unitName("org.gnome.Nautilus", "r"), "app-drift-org.gnome.Nautilus-r.scope");
    assert.equal(L.unitName("My Game (x64)-beta/ü", "r"), "app-drift-My_Game_x64_beta_-r.scope");
    assert.equal(L.unitName("", "r"), "app-drift-app-r.scope");
    assert.ok(L.unitName("x".repeat(500), "abcdef").length < 255);
});

test("command: desktop entry or id goes through gtk-launch", () => {
    const want = head("app-drift-steam-r.scope").concat("gtk-launch", "steam");
    assert.deepEqual(command("steam", "r"), want);
    assert.deepEqual(command({ id: "steam" }, "r"), want);
});

test("command: an array is passed argument for argument, nothing quoted or expanded", () => {
    const argv = ["/opt/My App/run", "--title", "a b", "${HOME} $$ %h ';\"", "-x"];
    assert.deepEqual(command(argv, "r"), head("app-drift-run-r.scope").concat(argv));
    assert.deepEqual(command(argv, "r", "game"), head("app-drift-game-r.scope").concat(argv));
});

test("command: nothing to start", () => {
    for (const t of [null, undefined, "", {}, [], [""]])
        assert.equal(L.command(t, "r"), null);
});

const live = spawnSync("systemctl", ["--user", "show-environment"]).status === 0 && spawnSync("qs", ["--version"]).status === 0;

test("Launch.app starts a process in its own app-drift scope", { skip: !live && "needs a systemd user manager and Quickshell" }, async () => {
    const dir = mkdtempSync(join(tmpdir(), "drift-launch-"));
    const out = join(dir, "pid");
    let pid = 0;
    try {
        // The whole kit: kit/launch's SystemMonitor imports ../qs.
        symlinkSync(fileURLToPath(new URL("..", kit)), join(dir, "kit"));
        // `$1` and `$$` must reach sh untouched.
        const argv = ["sh", "-c", 'echo "$$ $2" > "$1.tmp" && mv "$1.tmp" "$1"; exec sleep 30', "sh", out, "${HOME} a b"];
        writeFileSync(join(dir, "shell.qml"), `import QtQuick
import Quickshell
import "kit/launch"
ShellRoot {
    Component.onCompleted: Launch.app(${JSON.stringify(argv)}, "drift-test")
    Timer { interval: 800; running: true; onTriggered: Qt.exit(0) }
}
`);
        execFileSync("qs", ["-p", join(dir, "shell.qml")], { timeout: 20000, stdio: "ignore", env: { ...process.env, QT_QPA_PLATFORM: "offscreen" } });
        for (let i = 0; i < 50 && !existsSync(out); i++)
            await new Promise(r => setTimeout(r, 100));
        const [first, ...rest] = readFileSync(out, "utf8").trim().split(" ");
        pid = Number(first);
        assert.equal(rest.join(" "), "${HOME} a b");
        const cgroup = readFileSync(`/proc/${pid}/cgroup`, "utf8").trim();
        assert.match(cgroup, /\/app\.slice\/app-drift-drift_test-[a-z0-9]+\.scope$/);
        assert.notEqual(cgroup, readFileSync("/proc/self/cgroup", "utf8").trim());
    } finally {
        if (pid)
            process.kill(pid);
        rmSync(dir, { recursive: true, force: true });
    }
});

test("--expand-environment=no only where systemd-run knows it (254+)", () => {
    assert.equal(L.supportsNoExpand("systemd 262 (262.2-1-arch)\n+PAM"), true);
    assert.equal(L.supportsNoExpand("systemd 254 (254)"), true);
    assert.equal(L.supportsNoExpand("systemd 249 (249.11-0ubuntu3)"), false);
    assert.equal(L.supportsNoExpand(""), false);
    const old = command(["foot"], "r", "", false);
    assert.ok(!old.includes("--expand-environment=no"));
    assert.deepEqual(old.slice(-2), ["--", "foot"]);
});

test("the start is watched for its first second, the command passed on as it is", () => {
    const cmd = ["systemd-run", "--user", "--", "gtk-launch", "a b"];
    assert.deepEqual(JSON.parse(JSON.stringify(L.watched(cmd))), ["sh", "-c", L.WATCH, "drift-launch"].concat(cmd));
});

test("a failed start is named by the entry, its id or the program", () => {
    assert.equal(L.label({ id: "firefox.desktop", name: "Firefox" }), "Firefox");
    assert.equal(L.label({ id: "org.gnome.Nautilus.desktop" }), "org.gnome.Nautilus");
    assert.equal(L.label("steam.desktop"), "steam");
    assert.equal(L.label(["/usr/bin/xdg-open", "x"]), "xdg-open");
    assert.deepEqual(JSON.parse(JSON.stringify(L.failure("steam", 127))), ["steam did not start", "The program was not found."]);
    assert.match(L.failure(["foot"], 1)[1], /code 1/);
});

const watch = (argv, env = {}) => spawnSync("sh", ["-c", L.WATCH, "drift-launch", ...argv], { timeout: 60000, env: { ...process.env, ...env } });

test("watcher: an error in the first second is its code, at once", () => {
    // Its looks are counted, not timed, and a second apart: a busy machine starts a program late.
    const dir = mkdtempSync(join(tmpdir(), "drift-watch-"));
    const looks = join(dir, "looks");
    writeFileSync(join(dir, "sleep"), `#!/bin/sh\necho >> "${looks}"\nPATH=/usr/bin:/bin exec sleep 1\n`, { mode: 0o755 });
    const env = { PATH: `${dir}:${process.env.PATH}` };
    try {
        for (const [argv, code] of [[["sh", "-c", "exit 3"], 3], [["drift-no-such-program"], 127], [["true"], 0]]) {
            writeFileSync(looks, "");
            assert.equal(watch(argv, env).status, code);
            assert.ok(readFileSync(looks, "utf8").length < 10, "it waited although the start had ended");
        }
    } finally {
        rmSync(dir, { recursive: true, force: true });
    }
});

test("watcher: a program still running after a second is a good start and keeps running", () => {
    const dir = mkdtempSync(join(tmpdir(), "drift-watch-"));
    const out = join(dir, "pid");
    try {
        const r = watch(["sh", "-c", 'echo $$ > "$1"; exec sleep 300', "sh", out]);
        assert.equal(r.status, 0);
        const pid = Number(readFileSync(out, "utf8"));
        assert.doesNotThrow(() => process.kill(pid, 0), "the app died with the watcher");
        process.kill(pid);
    } finally {
        rmSync(dir, { recursive: true, force: true });
    }
});
