// Unit tests for parts/calendar/feeds.js: the feeds file as the Calendar page reads and writes it,
// and how it shows an address (never whole). Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const ctx = {};
vm.runInNewContext(readFileSync(new URL("../../parts/calendar/feeds.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "") + "\nthis.F = { parse, text, entry, masked, testLines };", ctx);
const F = ctx.F;
const plain = v => JSON.parse(JSON.stringify(v));

test("parse and text round-trip, comments and blank lines dropped", () => {
    const list = plain(F.parse("# mine\nhttps://a.example/x.ics Work  stuff\n\n/home/u/b.ics\n"));
    assert.deepEqual(list, [{ source: "https://a.example/x.ics", name: "Work  stuff" }, { source: "/home/u/b.ics", name: "" }]);
    assert.equal(F.text(list), "https://a.example/x.ics Work  stuff\n/home/u/b.ics\n");
});

test("a typed feed: trimmed, empty is nothing", () => {
    assert.deepEqual(plain(F.entry("  webcal://c.example/s ", " Home  ")), { source: "webcal://c.example/s", name: "Home" });
    assert.equal(F.entry("   ", "x"), null);
});

test("masked: the host, never the path or a login", () => {
    assert.equal(F.masked("https://outlook.example.com/owa/calendar/secret123/calendar.ics"), "outlook.example.com/ ••••••");
    assert.equal(F.masked("https://user:pw@dav.example/cal"), "dav.example/ ••••••");
    assert.equal(F.masked("/home/u/cal/team.ics"), "File team.ics");
});

test("test lines", () => {
    assert.deepEqual(plain(F.testLines('{"feeds":[{"name":"Work","events":1,"error":""},{"name":"feed 2","events":0,"error":"HTTP 404 Not Found"}]}')), ["Work: 1 event", "feed 2: HTTP 404 Not Found"]);
    assert.deepEqual(plain(F.testLines("")), ["The test did not run"]);
});
