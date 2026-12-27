// Unit tests for the body markup and the history file of drift · Notifications
// (kit/services/notifications.js: markup, safeLink, onDisk). Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import { loadClock } from "./clock-lib.mjs";

const ctx = { Clock: loadClock() };
vm.runInNewContext(readFileSync(new URL("../../kit/services/notifications.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "").replace(/^\.import .*$/gm, "") +
    "\nthis.X = { markup, safeLink, onDisk };", ctx);
const N = ctx.X;
const plain = v => JSON.parse(JSON.stringify(v));

test("markup: a picture never loads, it shows as text", () => {
    const out = N.markup('Look <img src="http://example.org/huge.png"> here');
    assert.equal(out, 'Look &lt;img src="http://example.org/huge.png"&gt; here');
    assert.ok(!/<img/i.test(out));
    assert.ok(!/<img/i.test(N.markup('<IMG SRC=file:///home/me/pic.png/>')));
    assert.ok(!/<img/i.test(N.markup('< img src="x">')));
});

test("markup: a link to a file or another scheme is its words alone", () => {
    assert.equal(N.markup('<a href="file:///etc/passwd">open</a>'), "open");
    assert.equal(N.markup("<a href='javascript:alert(1)'>x</a> y"), "x y");
    assert.equal(N.markup('<a href="smb://host/share">share</a>'), "share");
    assert.equal(N.markup('<a>no href</a>'), "no href");
    assert.equal(N.markup('<a href="&#102;ile:///etc">x</a>'), "x");
    assert.ok(!/<a/i.test(N.markup('<a href=" file:///x">a</a><a href="https://ok.org/ x">b</a>')));
});

test("markup: http, https and mailto links stay", () => {
    assert.equal(N.markup('<a href="https://example.org/?a=1&amp;b=2">web</a>'), '<a href="https://example.org/?a=1&b=2">web</a>');
    assert.equal(N.markup("<A HREF='http://example.org'>web</A>"), '<a href="http://example.org">web</a>');
    assert.equal(N.markup('<a href=mailto:me@example.org>mail</a>'), '<a href="mailto:me@example.org">mail</a>');
    assert.equal(N.markup('<a href="https://example.org" onclick="x" style="color:red">web</a>'), '<a href="https://example.org">web</a>');
    // An unclosed one is closed at the end; a stray closing tag goes.
    assert.equal(N.markup('<a href="https://a.org">a'), '<a href="https://a.org">a</a>');
    assert.equal(N.markup("x</a>"), "x");
    assert.equal(N.markup('<a href="file:///x">a <a href="https://b.org">b</a></a>'), 'a <a href="https://b.org">b</a>');
});

test("markup: b, i, u and line breaks stay, every other tag is text", () => {
    assert.equal(N.markup("<b>Hi</b> <i>there</i> <U>you</U>"), "<b>Hi</b> <i>there</i> <u>you</u>");
    assert.equal(N.markup("one<br/>two<BR>three"), "one<br>two<br>three");
    assert.equal(N.markup('<b class="x">b</b>'), "<b>b</b>");
    assert.equal(N.markup('<font size="7">big</font>'), '&lt;font size="7"&gt;big&lt;/font&gt;');
    assert.equal(N.markup("<span style='color:red'>x</span>"), "&lt;span style='color:red'&gt;x&lt;/span&gt;");
    assert.equal(N.markup("a < b > c"), "a &lt; b &gt; c");
    assert.equal(N.markup("<<b>>"), "&lt;<b>&gt;");
});

test("markup: entities stay correct", () => {
    assert.equal(N.markup("R&D &amp; AT&amp;T"), "R&amp;D &amp; AT&amp;T");
    assert.equal(N.markup("&lt;b&gt; &quot;x&quot; &nbsp; &#38; &#x26;"), "&lt;b&gt; &quot;x&quot; &nbsp; &#38; &#x26;");
    assert.equal(N.markup("&copy; &foo;"), "&amp;copy; &amp;foo;");
    assert.equal(N.markup(""), "");
    assert.equal(N.markup(undefined), "");
    assert.equal(N.markup("plain text"), "plain text");
});

test("safeLink: only http, https and mailto", () => {
    assert.equal(N.safeLink("https://example.org"), "https://example.org");
    assert.equal(N.safeLink(" HTTP://example.org "), "HTTP://example.org");
    assert.equal(N.safeLink("mailto:a@b.c"), "mailto:a@b.c");
    for (const bad of ["file:///etc/passwd", "javascript:x", "smb://h/s", "https://", "mailto:", "https://a b", "", undefined, "steam://run/1", "/home/me/x"])
        assert.equal(N.safeLink(bad), "", String(bad));
});

test("history file: off keeps nothing; never critical ones or ones a rule keeps out", () => {
    const e = (key, urgency, kept) => ({ key, time: 1, appName: "A", appIcon: "", summary: key, body: "", urgency, image: "", read: false, kept, actions: [{ id: "x" }] });
    const list = [e("normal", 1, true), e("low", 0, true), e("alarm", 2, true), e("ruled", 1, false)];
    assert.deepEqual(plain(N.onDisk(list, true)).map(s => s.key), ["normal", "low"]);
    assert.equal(N.onDisk(list, true)[0].actions, undefined);
    assert.deepEqual(plain(N.onDisk(list, false)), []);
});
