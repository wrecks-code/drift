// Quickshell runs the .js files QML imports in QV4, which lacks newer library methods that node has
// (matchAll made the launcher's file search throw). A node unit test cannot see that, so this
// bans them in every `.pragma library` file. Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { spawnSync } from "node:child_process";

const BANNED = ["matchAll", "replaceAll", "flatMap", "flat", "fromEntries", "allSettled", "trimStart", "trimEnd", "hasOwn", "findLast", "findLastIndex", "toSorted", "toReversed", "toSpliced", "with", "structuredClone", "at"];
const root = new URL("../../", import.meta.url);
const files = spawnSync("git", ["ls-files", "*.js"], { cwd: root, encoding: "utf8" }).stdout.split("\n")
    .filter(f => f && !f.startsWith("tests/") && /^\.pragma library/m.test(readFileSync(new URL(f, root), "utf8")));

test("QML-imported .js files use no library method QV4 lacks", () => {
    assert.ok(files.length > 20);
    const re = new RegExp(`(?:\\.|\\bArray\\.|\\bObject\\.|\\bPromise\\.|^|[^\\w.])(${BANNED.join("|")})\\s*\\(`, "g");
    const bad = [];
    for (const f of files)
        readFileSync(new URL(f, root), "utf8").split("\n").forEach((line, i) => {
            const code = line.replace(/\/\/.*$/, "").replace(/"(?:[^"\\]|\\.)*"|'(?:[^'\\]|\\.)*'/g, '""');
            for (const m of code.matchAll(re))
                if (m[0].startsWith(".") || /^(Object|Array|Promise)\./.test(m[0]) || m[1] === "structuredClone")
                    bad.push(`${f}:${i + 1}: ${m[1]}`);
        });
    assert.deepEqual(bad, []);
});
