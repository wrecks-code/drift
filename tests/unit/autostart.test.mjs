import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

// Settings → Autostart's logic (parts/autostart/autostart.js): which app a line starts, the waits a
// new app gets, one change at a time to a line, and the one list the page shows.
const src = readFileSync(new URL("../../parts/autostart/autostart.js", import.meta.url), "utf8").replace(/^\.pragma library$/m, "");
const A = new Function(src + "; return { programOf, idOf, appOf, classOf, waitsFor, withWait, delayOf, withDelay, otherWaits, column, cleanName, nameProblem, whereLine, items, ownStart, taken };")();

const app = (id, name, command, more) => Object.assign({ id, name, startupClass: "", categories: [], command: command.split(" ") }, more);
const APPS = [
    app("brave-browser", "Brave", "brave", { categories: ["Network", "WebBrowser"] }),
    app("brave-notes", "Notes", "brave --app=https://notes.example"),
    app("letschat", "Letschat", "/usr/bin/letschat %U", { categories: ["Network", "InstantMessaging"] }),
    app("org.gnome.Nautilus", "Files", "nautilus --new-window", { startupClass: "Nautilus" }),
    app("org.example.Sync", "Sync", "env X=1 syncer --start-minimized"),
];
const line = (name, command, more) => Object.assign({ on: true, name, waits: [], place: null, command }, more);

test("the program of a shell line, none for one that is more than a program", () => {
    assert.equal(A.programOf("env A=1 exec /opt/x/letschat --start-in-tray"), "letschat");
    assert.equal(A.programOf("\"/opt/x/tool\" -v"), "tool");
    assert.equal(A.programOf("$HOME/bin/x"), "");
    assert.equal(A.programOf("L=$(ls); grep x"), "");
    assert.equal(A.programOf(""), "");
});

test("the installed app a line starts: its id, its name, its program, the plainest one first", () => {
    const id = (name, command) => A.appOf(line(name, command), APPS)?.id;
    assert.equal(id("x", "gtk-launch org.gnome.Nautilus.desktop"), "org.gnome.Nautilus");
    assert.equal(id("x", "flatpak run --user org.example.Sync"), "org.example.Sync");
    assert.equal(id("files", "whatever"), "org.gnome.Nautilus");
    assert.equal(id("x", "letschat --start-in-tray"), "letschat");
    assert.equal(id("Web", "brave --restore"), "brave-browser", "not the web app in the same browser");
    assert.equal(id("x", "sh -c 'sleep 2; y'"), undefined);
    assert.equal(id("x", "gtk-launch gone"), undefined);
});

test("the window class: the line's own, the app's, the program; none for a script", () => {
    assert.equal(A.classOf(line("x", "letschat", { place: { class: "Mine", screen: "A" } }), APPS[2]), "Mine");
    assert.equal(A.classOf(line("x", "gtk-launch org.gnome.Nautilus"), APPS[3]), "Nautilus");
    assert.equal(A.classOf(line("x", "letschat"), APPS[2]), "letschat");
    assert.equal(A.classOf(line("x", "gtk-launch gone"), null), "gone");
    assert.equal(A.classOf(line("x", "openrgb -p day"), null), "openrgb");
    assert.equal(A.classOf(line("x", "sleep 3; y"), null), "");
});

test("what a new app waits for", () => {
    assert.deepEqual(A.waitsFor(APPS[3]), ["notifications"]);
    assert.deepEqual(A.waitsFor(APPS[0]), ["notifications", "network"]);
    assert.deepEqual(A.waitsFor(APPS[2]), ["notifications", "network", "tray"]);
    assert.deepEqual(A.waitsFor(APPS[4]), ["notifications", "tray"], "it starts hidden");
});

test("one wait switched, the others and their order kept", () => {
    const waits = ["window brave-browser", "network", "delay 5", "monitor ZEN"];
    assert.deepEqual(A.withWait(waits, "network", true), waits);
    assert.deepEqual(A.withWait(waits, "network", false), ["window brave-browser", "delay 5", "monitor ZEN"]);
    assert.deepEqual(A.withWait(waits, "tray", true), ["window brave-browser", "network", "tray", "delay 5", "monitor ZEN"]);
    assert.deepEqual(A.withWait(waits, "notifications", true)[0], "notifications");
    assert.deepEqual(A.otherWaits(waits), ["window brave-browser", "monitor ZEN"]);
    assert.deepEqual(A.otherWaits(["delay 2", "network", "delay 3"]), ["delay 3"], "the page shows the first delay only");
});

test("the delay in place, gone at 0 or empty", () => {
    assert.equal(A.delayOf(["tray", "delay 2.5"]), "2.5");
    assert.equal(A.delayOf(["tray"]), "");
    assert.deepEqual(A.withDelay(["delay 5", "tray"], "3"), ["delay 3", "tray"]);
    assert.deepEqual(A.withDelay(["tray"], " 3 "), ["tray", "delay 3"]);
    assert.deepEqual(A.withDelay(["delay 5", "tray"], ""), ["tray"]);
    assert.deepEqual(A.withDelay(["delay 5"], "0"), []);
});

test("the waits column: the monitor, an older workspace, neither", () => {
    assert.equal(A.column(["network"], { class: "x", screen: "Maker A" }), "network, screen x on Maker A");
    assert.equal(A.column([], { class: "x", workspace: "web" }), "place x on web");
    assert.equal(A.column(["network", "delay 5"], null), "network, delay 5");
});

test("a new name", () => {
    const entries = [line("Chat", "a"), line("Mail", "b")];
    assert.equal(A.cleanName("# a | b  c "), "a b c");
    assert.equal(A.nameProblem(" | ", "Chat", entries), "A name is needed");
    assert.equal(A.nameProblem("Mail", "Chat", entries), "Another entry has this name");
    assert.equal(A.nameProblem("Chat", "Chat", entries), "");
});

test("where its window opens, in words", () => {
    const choices = [{ label: "Focused monitor", desc: "" }, { label: "ZEN", desc: "Maker ZEN 1" }];
    assert.equal(A.whereLine(null, choices, { value: "" }), "");
    assert.equal(A.whereLine({ class: "x", screen: "Maker ZEN" }, choices, { value: "Maker ZEN 1" }), "Opens on ZEN");
    assert.equal(A.whereLine({ class: "x", screen: "Gone" }, choices, { value: "Gone" }), "Opens on Gone (not connected)");
    assert.equal(A.whereLine({ class: "x", workspace: "web" }, choices, { value: "" }), "Opens on workspace web");
});

test("one list by name, and what Add app leaves out", () => {
    const entries = [line("files", "nautilus"), line("My web app", "brave --app=https://x.example")];
    const installed = [{ id: "letschat.desktop", name: "Letschat", on: true }, { id: "org.example.Sync.desktop", name: "Sync", on: false }];
    assert.deepEqual(A.items(entries, installed).map(i => i.key), ["own:files", "app:letschat.desktop", "own:My web app", "app:org.example.Sync.desktop"]);
    assert.equal(A.ownStart(APPS[4], installed).id, "org.example.Sync.desktop");
    assert.equal(A.ownStart(APPS[0], installed), null);
    assert.deepEqual(A.taken([line("Files", "nautilus"), entries[1]], installed, APPS), ["org.gnome.Nautilus", "letschat"],
        "a web app does not take its browser, an entry that is off can be added");
});
