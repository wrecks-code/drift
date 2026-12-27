// Shared app icon lookup (kit/qs/iconfiles.js): which icons get their larger file instead of
// the picture Qt's theme lookup picks.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, mkdirSync, writeFileSync, mkdtempSync, rmSync } from "node:fs";
import { execFileSync } from "node:child_process";
import { tmpdir } from "node:os";
import { join, dirname } from "node:path";
import vm from "node:vm";

const ctx = {};
vm.runInNewContext(readFileSync(new URL("../../kit/qs/iconfiles.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "")
    + "\nthis.F = { listScript, themeScript, larger, pixels, found, watchFor };", ctx);
const F = ctx.F;

function touch(path, text = "") {
    mkdirSync(dirname(path), { recursive: true });
    writeFileSync(path, text);
}

// One app's sizes: 32x32, 128x128 and 256x256@2. Brave has a plain 256x256 file.
function tree(root, userIndex) {
    const user = join(root, "home/.local/share/icons/hicolor");
    const sys = join(root, "usr/share/icons");
    for (const d of ["32x32", "128x128", "256x256@2"])
        touch(join(user, d, "apps/some-launcher.png"));
    for (const d of ["32x32", "128x128", "256x256"])
        touch(join(sys, "hicolor", d, "apps/brave-browser.png"));
    touch(join(sys, "hicolor/scalable/apps/themed-app.svg"));
    touch(join(sys, "hicolor/32x32/apps/themed-app.png"));
    touch(join(sys, "hicolor/index.theme"), "[Icon Theme]\nDirectories=32x32/apps,128x128/apps,256x256/apps,256x256@2/apps,scalable/apps\n");
    if (userIndex)
        touch(join(user, "index.theme"), "[Icon Theme]\nDirectories=32x32/apps,128x128/apps,256x256/apps\n");
    touch(join(sys, "Base/index.theme"), "[Icon Theme]\nInherits=hicolor\nDirectories=64x64/apps\n");
    touch(join(sys, "Base/64x64/apps/themed-app.svg"));
    touch(join(sys, "Top/index.theme"), "[Icon Theme]\nInherits=Base,hicolor\nDirectories=48x48/apps\n");
    return { HOME: join(root, "home"), XDG_DATA_HOME: join(root, "home/.local/share"), XDG_DATA_DIRS: join(root, "usr/share"), PATH: process.env.PATH };
}

function run(env, theme) {
    const larger = F.larger(execFileSync("sh", ["-c", F.listScript], { env, encoding: "utf8" }).split("\n"));
    const names = Object.keys(larger);
    const themed = execFileSync("sh", ["-c", F.themeScript, "sh", theme, ...names], { env, encoding: "utf8" }).split("\n");
    for (const n of themed)
        delete larger[n];
    return larger;
}

test("folder sizes", () => {
    assert.equal(F.pixels("128x128"), 128);
    assert.equal(F.pixels("256x256@2"), 512);
    assert.equal(F.pixels("scalable"), Infinity);
    assert.equal(F.pixels("symbolic"), 0);
});

test("an icon whose large picture is only in a scaled folder gets that file; a themed one does not", () => {
    const root = mkdtempSync(join(tmpdir(), "iconfiles-"));
    try {
        const got = run(tree(root, false), "Top");
        assert.deepEqual(Object.keys(got).sort(), ["some-launcher"]);
        assert.match(got["some-launcher"], /hicolor\/256x256@2\/apps\/some-launcher\.png$/);
    } finally {
        rmSync(root, { recursive: true, force: true });
    }
});

test("Qt reads the first hicolor index.theme: folders it leaves out count as unseen", () => {
    const root = mkdtempSync(join(tmpdir(), "iconfiles-"));
    try {
        const env = tree(root, true);
        const larger = F.larger(execFileSync("sh", ["-c", F.listScript], { env, encoding: "utf8" }).split("\n"));
        // The user's index.theme lists no scalable/apps: the svg is unseen, so themed-app is a
        // candidate, but the theme (Base, inherited by Top) has it.
        assert.ok("themed-app" in larger);
        assert.ok(!("brave-browser" in larger));
        assert.deepEqual(Object.keys(run(env, "Top")).sort(), ["some-launcher"]);
    } finally {
        rmSync(root, { recursive: true, force: true });
    }
});

test("an icon Qt has none for gets its largest file, a pixmap only without another", () => {
    const h = "/u/icons/hicolor/";
    const lines = ["D\t48x48/apps", `F\t${h}48x48/apps/a.b.png`, `F\t${h}256x256/apps/a.b.png`, `F\t${h}symbolic/apps/c.svg`,
        "P\t/usr/share/pixmaps/a.b.png", "P\t/usr/share/pixmaps/old.png", `F\t${h}48x48/apps/other.png`, ""];
    assert.deepEqual({ ...F.found(lines, ["a.b", "old", "c", "none"]) }, { "a.b": h + "256x256/apps/a.b.png", old: "/usr/share/pixmaps/old.png" });
});

test("what is waited for: these names' pictures and the folders they can be in, nothing else", () => {
    const re = new RegExp(F.watchFor(["a.b", "c++"]));
    for (const path of ["/i/hicolor/48x48/apps/a.b.png", "/i/hicolor/scalable/apps/c++.svg", "/i/hicolor", "/home/.icons", "/i/hicolor/256x256@2", "/i/hicolor/48x48/apps"])
        assert.match(path, re);
    for (const path of ["/i/hicolor/48x48/apps/aXb.png", "/i/hicolor/48x48/apps/xa.b.png", "/i/hicolor/icon-theme.cache", "/i/hicolor/48x48/mimetypes"])
        assert.doesNotMatch(path, re);
});
