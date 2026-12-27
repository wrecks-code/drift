// Unit tests for surfaces/clipboard/clip.js: reading cliphist's list. Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const ctx = {};
vm.runInNewContext(readFileSync(new URL("../../surfaces/clipboard/clip.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "") + "\nthis.C = { parseLine, parseList, filePaths, filter, mediaKind, fileUri, title, subtitle, keepSelection };", ctx);
const C = ctx.C;
// Arrays from the vm's realm, compared as plain values.
const plain = x => JSON.parse(JSON.stringify(x));

test("parseLine: an image with its type, size and pixels", () => {
    const e = C.parseLine("3\t[[ binary data 29 KiB png 329x200 ]]");
    assert.equal(e.id, "3");
    assert.equal(e.kind, "image");
    assert.equal(e.mime, "image/png");
    assert.equal(e.width, 329);
    assert.equal(e.height, 200);
    assert.equal(e.size, "29 KiB");
    assert.equal(C.subtitle(e, "/home/x"), "PNG  ·  329 × 200  ·  29 KiB");
});

test("parseLine: binary data that isn't a picture, text, links, colours", () => {
    assert.equal(C.parseLine("4\t[[ binary data 1.2 MiB pdf ]]").kind, "binary");
    const t = C.parseLine("1\t— A solo dev");
    assert.equal(t.kind, "text");
    assert.equal(C.title(t), "— A solo dev");
    assert.equal(C.parseLine("2\thttps://example.org/a?b=1").kind, "link");
    assert.equal(C.parseLine("2\tsee https://example.org").kind, "text");
    assert.equal(C.parseLine("5\t#1e66f5").colour, "#1e66f5");
    assert.equal(C.parseLine("garbage"), null);
    assert.equal(C.parseLine("x\ty"), null);
});

test("filePaths: file managers' URIs, prefixed or not, decoded; one plain path", () => {
    assert.deepEqual(plain(C.filePaths("copy file:///home/x/My%20Pic.png file:///home/x/b.mp4")), ["/home/x/My Pic.png", "/home/x/b.mp4"]);
    assert.deepEqual(plain(C.filePaths("file:///tmp/a")), ["/tmp/a"]);
    assert.deepEqual(plain(C.filePaths("/home/x/notes.txt")), ["/home/x/notes.txt"]);
    assert.deepEqual(plain(C.filePaths("/home/x/notes.txt and more")), []);
    assert.deepEqual(plain(C.filePaths("/")), []);
    assert.deepEqual(plain(C.filePaths("hello")), []);
    const e = C.parseLine("7\tfile:///home/x/a.png file:///home/x/b.png");
    assert.equal(e.kind, "file");
    assert.equal(C.title(e), "2 files");
    assert.equal(C.subtitle(e), "a.png, b.png");
    assert.equal(C.subtitle(C.parseLine("8\tfile:///home/x/Pictures/a.png"), "/home/x"), "~/Pictures");
});

test("filter: kind and every word of the query", () => {
    const all = C.parseList("5\tfile:///home/x/a.png\n4\thttps://a.org\n3\t[[ binary data 2 KiB png 2x2 ]]\n2\tHello World\n1\tbye");
    assert.equal(all.length, 5);
    assert.deepEqual(plain(C.filter(all, "all", "").map(e => e.id)), ["5", "4", "3", "2", "1"]);
    assert.deepEqual(plain(C.filter(all, "text", "").map(e => e.id)), ["4", "2", "1"]);
    assert.deepEqual(plain(C.filter(all, "image", "").map(e => e.id)), ["5", "3"]);
    assert.deepEqual(plain(C.filter(all, "file", "").map(e => e.id)), ["5"]);
    assert.deepEqual(plain(C.filter(all, "all", "world hel").map(e => e.id)), ["2"]);
    assert.deepEqual(plain(C.filter(all, "all", "image").map(e => e.id)), ["3"]);
});

test("mediaKind and the thumbnail URI", () => {
    assert.equal(C.mediaKind("/a/b.MKV"), "video");
    assert.equal(C.mediaKind("/a/b.flac"), "audio");
    assert.equal(C.mediaKind("/a/b"), "folder");
    assert.equal(C.fileUri("/home/x/My Pic (1).png"), "file:///home/x/My%20Pic%20%281%29.png");
});

test("keepSelection: the same entry, else the same place", () => {
    const list = [{ id: "9" }, { id: "8" }, { id: "7" }];
    assert.equal(C.keepSelection(list, "7", 0), 2);
    assert.equal(C.keepSelection(list, "1", 5), 2);
    assert.equal(C.keepSelection([], "1", 3), 0);
});

test("copied files paste as files, a typed path as text", () => {
    assert.equal(C.parseLine("1\tcopy file:///home/x/a.png").mime, "text/uri-list");
    assert.equal(C.parseLine("1\tfile:///home/x/a.png").mime, "text/uri-list");
    assert.equal(C.parseLine("1\t/home/x/a.png").mime, undefined);
});
