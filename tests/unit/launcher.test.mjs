// Unit tests for surfaces/launcher/calc.js and emoji.js and kit/launch/paste.js. Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import { spawnSync } from "node:child_process";
import { mkdtempSync, mkdirSync, writeFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

function load(path, names) {
    const ctx = {};
    vm.runInNewContext(readFileSync(new URL("../../" + path, import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "") + `\nthis.M = { ${names} };`, ctx);
    return ctx.M;
}
const C = load("surfaces/launcher/calc.js", "evaluate, detect, fromQalc");
const E = load("surfaces/launcher/emoji.js", "parse, parseSymbols, search");
const S = load("surfaces/launcher/symbols.js", "text");
const F = load("surfaces/launcher/files.js", "command, parse, roots, escapeGlob");
const P = load("kit/launch/paste.js", "isTerminal, textCommand");
const result = q => C.detect(q)?.value;

test("calculator: arithmetic, precedence, functions, percent", () => {
    assert.equal(result("= 17*23"), "391");
    assert.equal(result("17*23="), "391");
    assert.equal(result("2^10"), "1024");
    assert.equal(result("2**3**2"), "512");
    assert.equal(result("-2^2"), "-4");
    assert.equal(result("2+3*4"), "14");
    assert.equal(result("(2+3)*4"), "20");
    assert.equal(result("2(3+4)"), "14");
    assert.equal(result("10 % 3"), "1");
    assert.equal(result("200 + 10%"), "220");
    assert.equal(result("20% of 50"), "10");
    assert.equal(result("0.1+0.2"), "0.3");
    assert.equal(result("1,5*2"), "3");
    assert.equal(result("12 ÷ 4 × 3"), "9");
    assert.equal(result("sqrt(16)"), "4");
    assert.equal(result("=2pi"), "6.28318530718");
    assert.equal(result("=42"), "42");
});

test("calculator: ordinary searches are left alone", () => {
    for (const q of ["", "firefox", "42", "-5", "pi", "7-zip", "192.168.1.1", "2026-12-08", "1/0", "2+", "(", "constructor(1)", "3 days"])
        assert.equal(C.detect(q), null, q);
});

test("calculator: what goes to qalc", () => {
    assert.equal(C.detect("5 km in miles").ask, "5 km to -miles");
    assert.equal(C.detect("5 in in cm").ask, "5 in to -cm");
    assert.equal(C.detect("10 eur to usd").ask, "10 eur to -usd");
    assert.equal(C.detect("= 255 to hex").ask, "255 to hex");
    assert.equal(C.detect("=5 miles").ask, "5 miles");
});

test("calculator: nothing that runs a program or writes a file reaches qalc", () => {
    for (const q of ["=command(\"ls\")", "= Command(rm)", "=xcommand(a)", "=load(x)", "=export(x)", "=save(1;x)", "=plot(x)", "=x:=2", "1 command to load"])
        assert.equal(C.detect(q)?.ask ?? "", "", q);
});

test("calculator: reading qalc", () => {
    assert.equal(C.fromQalc("3.106855961 mi\n", "5 km to -miles", false), "3.106855961 mi");
    assert.equal(C.fromQalc("11.378 $\n", "10 eur to -usd", false), "11.378 $");
    assert.equal(C.fromQalc("−4 °C\n", "x", false), "-4 °C");
    assert.equal(C.fromQalc("−2.592E17i(i pa·s) / a\n", "3 days to -paris", false), "");
    assert.equal(C.fromQalc("1 / 0\n", "1/0", true), "");
    assert.equal(C.fromQalc("x + 1.414\n", "sqrt(2)+x", true), "x + 1.414");
    assert.equal(C.fromQalc("", "x", true), "");
});

const sample = [
    "# group: People & Body",
    "1F44B                                                  ; fully-qualified     # 👋 E0.6 waving hand",
    "1F44D                                                  ; fully-qualified     # 👍 E0.6 thumbs up",
    "1F44D 1F3FB                                            ; fully-qualified     # 👍🏻 E1.0 thumbs up: light skin tone",
    "1F44E                                                  ; fully-qualified     # 👎 E0.6 thumbs down",
    "263A                                                   ; unqualified         # ☺ E0.6 smiling face"
].join("\n");

test("emoji: reading emoji-test.txt and searching it", () => {
    const list = E.parse(sample);
    assert.deepEqual([...list.map(e => e.c)], ["👋", "👍", "👎"]);
    assert.equal(E.search(list, "thumbs", 8)[0].c, "👍");
    assert.equal(E.search(list, "down thu", 8)[0].c, "👎");
    assert.equal(E.search(list, "", 2).length, 2);
    assert.equal(E.search(list, "zebra", 8).length, 0);
});

test("symbols: every line is a character and a name", () => {
    const list = E.parseSymbols(S.text);
    assert.ok(list.every(e => [...e.c].length === 1 && e.n.length > 1));
    assert.equal(new Set(list.map(e => e.c)).size, list.length);
    assert.equal(E.search(list, "right arrow", 8)[0].c, "→");
});

test("paste: terminals use other keys, the text is an argument", () => {
    assert.ok(P.isTerminal("com.mitchellh.ghostty"));
    assert.ok(P.isTerminal("kitty"));
    assert.ok(!P.isTerminal("brave-browser"));
    assert.ok(!P.isTerminal(""));
    const cmd = P.textCommand("$(x)", true, false);
    assert.deepEqual([...cmd.slice(3)], ["sh", "$(x)", "", "1", "0"]);
    assert.ok(!cmd[2].includes("$(x)"));
});

const home = "/home/u";
const english = F.roots("", home);

test("file search: folders come from user-dirs.dirs, English names when missing", () => {
    assert.deepEqual([...english], ["Documents", "Downloads", "Pictures", "Videos", "Music", "Desktop"].map(d => `${home}/${d}/`));
    const text = '# comment\nXDG_DOCUMENTS_DIR="$HOME/Dokumente"\nXDG_PICTURES_DIR="$HOME/Bilder/"\nXDG_DESKTOP_DIR="$HOME/"\nXDG_MUSIC_DIR="/mnt/elsewhere"\n';
    assert.deepEqual([...F.roots(text, home)], [`${home}/Dokumente/`, `${home}/Downloads/`, `${home}/Bilder/`, `${home}/Videos/`, `${home}/Music/`, `${home}/Desktop/`]);
});

test("file search: one plocate run per folder, the query after the folder and never an option", () => {
    const c = [...F.command("-rf report", english)];
    assert.match(c[c.indexOf("-c") + 1], /plocate -i -l .*-- "\$r\*\$q\*"/);
    assert.equal(c[c.indexOf("sh") + 4], "-rf report");
    assert.deepEqual(c.slice(-english.length), [...english]);
    assert.equal(F.escapeGlob("a*b?[c]\\d"), "a\\*b\\?\\[c]\\\\d");
});

test("file search: only the user's folders, no hidden paths, no repeats, at most the limit", () => {
    const roots = ["/home/u/Documents/", "/home/u/Downloads/"];
    const text = ["/usr/share/doc/report.txt", "/home/u/Documents/report.pdf", "/home/u/.cache/Documents/x", "/home/u/Documents/.hidden/report",
                  "/home/u/Documents/report.pdf", "/home/u/Downloads/report-2.pdf", "/home/u/Downloads/report-3.pdf", ""].join("\n");
    assert.deepEqual([...F.parse(text, roots, 2)], ["/home/u/Documents/report.pdf", "/home/u/Downloads/report-2.pdf"]);
    assert.deepEqual([...F.parse("", roots, 3)], []);
});

test("file search: 1000 hidden hits before the first real one still return the real one", () => {
    const hidden = Array.from({ length: 1000 }, (_, i) => `/home/u/.cache/app/readme-${i}.md`);
    const text = [...hidden, "/home/u/Dokumente/readme.md"].join("\n");
    assert.deepEqual([...F.parse(text, F.roots('XDG_DOCUMENTS_DIR="$HOME/Dokumente"', home), 5, "readme")], ["/home/u/Dokumente/readme.md"]);
});

test("file search: the query must be in the file name, not a folder above it", () => {
    const text = "/home/u/Documents/readme-notes/a.txt\n/home/u/Documents/Readme.md";
    assert.deepEqual([...F.parse(text, english, 5, "README")], ["/home/u/Documents/Readme.md"]);
});

test("file search: the real plocate finds a file in a private index", { skip: spawnSync("plocate", ["-V"]).error ? "plocate is not installed" : false }, () => {
    const dir = mkdtempSync(join(tmpdir(), "drift-plocate-"));
    try {
        mkdirSync(join(dir, "Documents"));
        writeFileSync(join(dir, "Documents", "Quarterly Report.txt"), "");
        writeFileSync(join(dir, "Documents", "other.txt"), "");
        const db = join(dir, "db");
        // Ubuntu installs plocate's updatedb as updatedb.plocate (in /usr/sbin).
        const build = ["updatedb.plocate", "/usr/sbin/updatedb.plocate", "updatedb"].map(u => spawnSync(u, ["-l", "0", "-U", dir, "-o", db])).find(r => r.status === 0);
        assert.ok(build, "plocate's updatedb ran");
        // -d: this index only. With LOCATE_PATH plocate reads the system's first, and stops where that
        // one is still empty (a fresh install before its timer ran).
        mkdirSync(join(dir, "bin"));
        writeFileSync(join(dir, "bin", "plocate"), `#!/bin/sh\nPATH=\${PATH#*:} exec plocate -d "${db}" "$@"\n`, { mode: 0o755 });
        const c = [...F.command("quarterly rep", [dir + "/Documents/"])];
        const r = spawnSync(c[0], c.slice(1), { encoding: "utf8", env: { ...process.env, PATH: join(dir, "bin") + ":" + process.env.PATH } });
        assert.deepEqual([...F.parse(r.stdout, [dir + "/Documents/"], 5, "quarterly rep")], [dir + "/Documents/Quarterly Report.txt"]);
    } finally {
        rmSync(dir, { recursive: true, force: true });
    }
});

// The launcher's system rows come from kit/qs/power.js: no command line of their own, and
// Enter on a row that needs the hold opens the power menu instead of running it.
const PW = load("kit/qs/power.js", "ACTIONS, names, selectShortcut, launcherRoute");
const power = id => PW.ACTIONS.find(a => a.id === id);

test("launcher system rows: Reboot, Power off and Log out go to the power menu, never run", () => {
    for (const id of ["reboot", "poweroff", "logout"])
        assert.equal(PW.launcherRoute(power(id)), "menu", id);
    for (const id of ["lock", "suspend"])
        assert.equal(PW.launcherRoute(power(id)), "run", id);
    assert.equal(PW.selectShortcut(power("poweroff"), "DP-1"), "select-poweroff-DP-1");
});

test("launcher system rows: the power menu's names, the old words still find them", () => {
    const found = q => PW.ACTIONS.filter(a => PW.names(a).some(w => w.startsWith(q))).map(a => a.name);
    assert.equal(found("shut").join(), ["Power off"].join());
    assert.equal(found("restart").join(), ["Reboot"].join());
    assert.equal(found("sperren").join(), ["Lock"].join());
    assert.equal(found("standby").join(), ["Suspend", "Hibernate"].join());
    assert.equal(found("hibern").join(), ["Hibernate"].join());
    assert.equal(found("logout").join(), ["Log out"].join());
});

test("launcher Search.qml holds no power command line", () => {
    const src = readFileSync(new URL("../../surfaces/launcher/Search.qml", import.meta.url), "utf8");
    assert.doesNotMatch(src, /systemctl|loginctl|hl\.dsp\.exit/);
    assert.match(src, /P\.launcherRoute\(a\.action\) === "menu"/);
});

test("launcher and Quick Settings run no power command line of their own", () => {
    const search = readFileSync(new URL("../../surfaces/launcher/Search.qml", import.meta.url), "utf8");
    assert.doesNotMatch(search, /spawn\(a\.action\.cmd\)/);
    assert.match(search, /power\.run\(a\.action\)/);
    const page = readFileSync(new URL("../../parts/quickSettings/PowerPage.qml", import.meta.url), "utf8");
    assert.doesNotMatch(page, /modelData\.cmd/);
    assert.match(page, /launcherRoute\(a\) === "menu"/);
});

const W = load("parts/launcher/web.js", "ENGINES, KEYS, engine, searchUrl, validUrl, host, urlProblem, keyProblem, entry, byKey");
test("web search: the picked engine, an own address with %s, Google otherwise", () => {
    assert.equal(W.engine("google", "").name, "Google");
    assert.equal(W.engine("duckduckgo", "").name, "DuckDuckGo");
    assert.equal(W.engine("startpage", "").name, "Startpage");
    assert.equal(W.engine("nope", "").name, "Google");
    assert.equal(W.engine("custom", "").name, "Google");
    assert.equal(W.engine("custom", "https://search.example.org/?q=").name, "Google");
    assert.equal(W.engine("custom", "javascript:alert(%s)").name, "Google");
    const own = W.engine("custom", " https://www.search.example.org/?q=%s&lang=en ");
    assert.equal(own.name, "search.example.org");
    assert.equal(W.searchUrl(own.url, "a b&c"), "https://www.search.example.org/?q=a%20b%26c&lang=en");
    assert.equal(W.searchUrl(W.engine("duckduckgo", "").url, "drift"), "https://duckduckgo.com/?q=drift");
});
test("web search keys: the built-in ones, each once with a usable address", () => {
    assert.equal(new Set(W.KEYS.map(e => e.key)).size, W.KEYS.length);
    assert.ok(W.KEYS.every(e => W.validUrl(e.url) && W.entry(e.key, e.name, e.url, [])));
    assert.equal(W.byKey("yt", []).name, "YouTube");
    assert.equal(W.byKey("constructor", []), null);
});
test("web search keys: an own one wins, a broken one is skipped", () => {
    const own = [null, { key: "gh", name: "Broken", url: "ftp://example.org/%s" }, W.entry(" YT ", "", "https://www.video.example/?q=%s", [])];
    assert.deepEqual({ ...own[2] }, { key: "yt", name: "video.example", url: "https://www.video.example/?q=%s" });
    assert.equal(W.byKey("yt", own).url, "https://www.video.example/?q=%s");
    assert.equal(W.byKey("gh", own).name, "GitHub");
    assert.equal(W.byKey("nope", own), null);
});
test("web search keys: what the page refuses, and why", () => {
    const own = [{ key: "osm", name: "OpenStreetMap", url: "https://osm.example/?q=%s" }];
    assert.equal(W.urlProblem(""), "");
    assert.equal(W.urlProblem("https://example.org/?q=%s"), "");
    assert.equal(W.urlProblem("https://example.org/?q="), "Needs %s");
    for (const url of ["ftp://example.org/%s", "javascript:alert(%s)", "file:///%s", "example.org/%s"]) {
        assert.match(W.urlProblem(url), /https:/);
        assert.equal(W.entry("x", "X", url, []), null);
    }
    assert.equal(W.keyProblem("maps", own), "");
    for (const key of ["OSM", "two words", ":x", "=x"]) {
        assert.notEqual(W.keyProblem(key, own), "");
        assert.equal(W.entry(key, "", "https://example.org/?q=%s", own), null);
    }
    assert.equal(W.entry("", "", "https://example.org/?q=%s", own), null);
});
