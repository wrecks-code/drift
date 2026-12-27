import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

// Settings → Keys' logic (parts/keys/keys.js): a key press as Hyprland names it, the page's list,
// the search over `drift keys --json`.
const src = readFileSync(new URL("../../parts/keys/keys.js", import.meta.url), "utf8").replace(/^\.pragma library$/m, "");
const K = new Function(src + "; return { fromEvent, spec, parse, shown, keyId, actions, kinds, action, ofKind, describe, typed, problem, put, removeAt, clashes, filter, sections, subtitle, category, words, name, caps, rows, editable, rowSubtitle, appShortcuts, isShortcut, shortcutName, capsOf, LAUNCHER, SETTINGS, OVERVIEW };")();

const META = 0x10000000, SHIFT = 0x02000000, CTRL = 0x04000000, ALT = 0x08000000;

test("a pressed key as Hyprland binds it", () => {
    // B with Super and Shift held: a letter, upper case, whatever Shift did to it.
    assert.deepEqual(K.fromEvent(0x42, 56, META | SHIFT), { key: "B", mods: ["SUPER", "SHIFT"] });
    // The number row by its keycode: Shift+7 on a German layout is "/" to Qt, still 7 to Hyprland.
    assert.deepEqual(K.fromEvent(0x2f, 16, META | SHIFT), { key: "7", mods: ["SUPER", "SHIFT"] });
    assert.deepEqual(K.fromEvent(0x30, 19, META), { key: "0", mods: ["SUPER"] });
    assert.equal(K.fromEvent(0x01000031, 68, CTRL | ALT).key, "F2");
    assert.equal(K.fromEvent(0x01000012, 113, META).key, "left");
    assert.equal(K.fromEvent(0x01000009, 107, 0).key, "Print");
    assert.equal(K.fromEvent(0x01000072, 123, 0).key, "XF86AudioRaiseVolume");
    assert.equal(K.fromEvent(0x2c, 59, META).key, "comma");
    // Punctuation typed with Shift: the keycode, which Hyprland matches without the modifiers.
    assert.deepEqual(K.fromEvent(0x3b, 59, META | SHIFT), { key: "code:59", mods: ["SUPER", "SHIFT"] });
    // A modifier alone: no key yet.
    assert.deepEqual(K.fromEvent(0x01000022, 133, META), { key: "", mods: ["SUPER"] });
    assert.deepEqual(K.fromEvent(0x01000020, 50, SHIFT), { key: "", mods: ["SHIFT"] });
});

test("one spelling for storing, one for people, one id", () => {
    const k = K.parse("shift+super + b");
    assert.deepEqual(k, { key: "B", mods: ["SHIFT", "SUPER"] });
    assert.equal(K.spec(k), "SUPER + SHIFT + B");
    assert.equal(K.shown(k), "Super+Shift+B");
    assert.equal(K.shown("SUPER + CTRL + ALT + SHIFT + comma"), "Super+Ctrl+Alt+Shift+,");
    assert.equal(K.keyId("SUPER + SHIFT + B"), "65:b");
    assert.equal(K.keyId("CONTROL + Next"), "4:page_down");
    assert.equal(K.spec({ key: "", mods: ["SUPER"] }), "");
});

test("every action belongs to a kind the page shows, ids unique", () => {
    const ids = K.actions.map(a => a.id);
    assert.equal(new Set(ids).size, ids.length);
    for (const a of K.actions)
        assert.ok(K.kinds.includes(a.kind), a.id);
    for (const kind of K.kinds)
        assert.ok(K.ofKind(kind).length > 0, kind);
    assert.equal(K.action("launcher").kind, "Drift");
});

test("what is missing before a key can be saved", () => {
    assert.equal(K.problem({ key: "", action: "close", arg: "" }), "Press a key first");
    assert.equal(K.problem({ key: "SUPER + B", action: "app", arg: "" }), "Pick an app");
    assert.equal(K.problem({ key: "SUPER + B", action: "command", arg: "  " }), "Enter a command");
    assert.match(K.problem({ key: "SUPER + B", action: "workspace", arg: "a b" }), /workspace/);
    assert.equal(K.problem({ key: "SUPER + B", action: "workspace", arg: "web" }), "");
    assert.equal(K.problem({ key: "SUPER + B", action: "close", arg: "" }), "");
});

test("a key without a description gets one from what it does", () => {
    assert.equal(K.describe({ action: "app", arg: "firefox" }, "Firefox"), "Firefox");
    assert.equal(K.describe({ action: "command", arg: "foot" }), "run foot");
    assert.equal(K.describe({ action: "close" }), "close window");
    assert.equal(K.describe({ action: "moveToWorkspace", arg: "3" }), "window to workspace 3");
    assert.equal(K.describe({ action: "launcher" }), "launcher");
});

test("a generated description is no typed one: it follows the action after an edit", () => {
    // Stored by an older version: the text describe made is read back as empty.
    assert.equal(K.typed({ action: "app", arg: "firefox", description: "Firefox" }, "Firefox"), "");
    assert.equal(K.typed({ action: "app", arg: "firefox", description: "firefox" }, ""), "");
    assert.equal(K.typed({ action: "workspace", arg: "3", description: "workspace 3" }), "");
    assert.equal(K.typed({ action: "command", arg: "foot", description: "run foot" }), "");
    // What the user typed stays.
    assert.equal(K.typed({ action: "app", arg: "firefox", description: "Browser" }, "Firefox"), "Browser");
    assert.equal(K.typed({ action: "close", description: " shut it " }), "shut it");
    assert.equal(K.typed({ action: "close" }), "");
});

test("the page's list: one entry per key", () => {
    const list = [{ key: "SUPER + B", action: "close" }, { key: "SUPER + C", action: "pin" }];
    // A new key at the end; one that names a key already listed replaces that entry.
    assert.deepEqual(K.put(list, -1, { key: "SUPER + D", action: "float" }).map(b => b.key), ["SUPER + B", "SUPER + C", "SUPER + D"]);
    assert.deepEqual(K.put(list, -1, { key: "super + b", action: "float" }).map(b => b.action), ["pin", "float"]);
    // Changing an entry's key onto another entry's key: the other one goes.
    assert.deepEqual(K.put(list, 0, { key: "SUPER + C", action: "close" }), [{ key: "SUPER + C", action: "close" }]);
    assert.deepEqual(K.put(list, 1, { key: "SUPER + E", action: "pin" }).map(b => b.key), ["SUPER + B", "SUPER + E"]);
    assert.deepEqual(K.removeAt(list, 0).map(b => b.key), ["SUPER + C"]);
    assert.deepEqual(K.put(undefined, -1, { key: "SUPER + B", action: "close" }).length, 1);
});

const LIST = [
    { id: "64:v", key: "Super+V", spec: "SUPER + V", description: "clipboard history", section: "Panels", source: "drift", where: "Drift", what: "", page: -1 },
    { id: "64:t", key: "Super+T", spec: "SUPER + T", description: "", section: "Yours", source: "config", where: "~/.config/hypr/custom.lua:4", what: "run ghostty", page: -1 },
    { id: "64:t", key: "Super+T", spec: "SUPER + T", description: "terminal", section: "Yours", source: "page", where: "Settings → Keys", what: "command foot", page: 0 },
    { id: "65:h", key: "Super+Shift+H", spec: "SUPER + SHIFT + H", description: "", section: "Yours", source: "other", where: "", what: "", page: -1 },
];

test("what a new or changed key would meet", () => {
    assert.deepEqual(K.clashes(LIST, "SUPER + V", -1).map(c => c.source), ["drift"]);
    // The page's own entry is not in its own way; the line in custom.lua is.
    assert.deepEqual(K.clashes(LIST, "SUPER + T", 0).map(c => c.source), ["config"]);
    assert.deepEqual(K.clashes(LIST, "SUPER + T", -1).map(c => c.source), ["config", "page"]);
    assert.deepEqual(K.clashes(LIST, "SUPER + B", -1), []);
    assert.deepEqual(K.clashes(LIST, "", -1), []);
});

test("search: every word in the key, the description, what it does or where it is", () => {
    assert.deepEqual(K.filter(LIST, "").length, 4);
    assert.deepEqual(K.filter(LIST, "clip").map(b => b.id), ["64:v"]);
    assert.deepEqual(K.filter(LIST, "super+t ghostty").map(b => b.source), ["config"]);
    assert.deepEqual(K.filter(LIST, "custom.lua").map(b => b.source), ["config"]);
    assert.deepEqual(K.filter(LIST, "SUPER + V").map(b => b.id), ["64:v"]);
    assert.deepEqual(K.filter(LIST, "nothing like it"), []);
    assert.deepEqual(K.filter(LIST, "run ghostty").map(b => b.source), ["config"]);
    assert.deepEqual(K.filter(LIST, "apps terminal").map(b => b.source), ["page"]);
    assert.deepEqual(K.sections(LIST), ["Panels", "Apps", "Other"]);
});

test("a row says where a key comes from unless it is Drift's", () => {
    assert.equal(K.subtitle(LIST[0]), "");
    assert.equal(K.subtitle(LIST[1]), "custom.lua:4");
    assert.equal(K.subtitle(LIST[2]), "Added here");
    assert.match(K.subtitle(LIST[3]), /no line names it/);
});

// The function on the left, its keys on the right as caps, categories as headers.
test("a key's category: Drift's group, or a guess from what yours does", () => {
    assert.equal(K.category(LIST[0]), "Panels");
    assert.equal(K.category(LIST[1]), "Apps");
    assert.equal(K.category(LIST[3]), "Other");
    const yours = what => K.category({ section: "Yours", what });
    assert.equal(yours("close"), "Windows");
    assert.equal(yours("workspace 3"), "Workspaces");
    assert.equal(yours('focus({ workspace = "e+1" })'), "Workspaces");
    assert.equal(yours('window.fullscreen({ mode = "maximized", action = "toggle" })'), "Windows");
    assert.equal(yours("layout(\"togglesplit\")"), "Windows");
    assert.equal(yours("launcher"), "Panels");
    assert.equal(yours("exit()"), "Session");
    assert.equal(yours('dpms({ action = "toggle" })'), "Session");
});
test("a key's name: its description, else your line in words", () => {
    assert.equal(K.name(LIST[0]), "Clipboard history");
    assert.equal(K.name(LIST[1]), "Run ghostty");
    assert.equal(K.name(LIST[3]), "Unnamed key");
    assert.equal(K.words('focus({ workspace = "e+1" })'), "Focus the next workspace");
    assert.equal(K.words('window.move({ workspace = "e-1" })'), "Move window to the previous workspace");
    assert.equal(K.words('focus({ workspace = "3" })'), "Focus workspace 3");
    // Short names: a command by its program, the numbers that say how much.
    assert.equal(K.words("run /usr/bin/ghostty --class=term -e btop --some --long --flags"), "Run ghostty");
    assert.equal(K.words("window.resize({ x = -100, y = 0, relative = true })"), "Resize window x -100");
    assert.equal(K.words("window.close()"), "Close window");
    assert.equal(K.words('window.fullscreen({ mode = "maximized", action = "toggle" })'), "Fullscreen window maximized");
    assert.equal(K.words("exit()"), "Exit");
});
test("a key as caps", () => {
    assert.deepEqual(K.caps("Super+Shift+S"), ["Super", "Shift", "S"]);
    assert.deepEqual(K.caps("Super (tap)"), ["Super"]);
    assert.deepEqual(K.caps("Super+-"), ["Super", "-"]);
    assert.deepEqual(K.caps("Super+Shift+="), ["Super", "Shift", "="]);
    assert.deepEqual(K.caps("Super+Ctrl+left"), ["Super", "Ctrl", "←"]);
    assert.deepEqual(K.caps("Super+bracketleft"), ["Super", "["]);
    assert.deepEqual(K.caps("Volume up"), ["Volume up"]);
    assert.deepEqual(K.caps({ key: "Super+drag" }), ["Super", "drag"]);
});
test("one row per function: its keys together, categories in order, a click edits yours or Drift's", () => {
    const two = [
        { id: "64:next", key: "Super+Page Down", description: "", section: "Yours", source: "config", where: "a.lua:1", what: 'focus({ workspace = "e+1" })' },
        LIST[0],
        { id: "64:u", key: "Super+U", description: "", section: "Yours", source: "config", where: "a.lua:2", what: 'focus({ workspace = "e+1" })' },
        LIST[3],
        { id: "65:j", key: "Super+Shift+J", description: "", section: "Yours", source: "other", where: "", what: "" },
    ];
    const r = K.rows(two);
    assert.deepEqual(r.map(x => [x.section, x.name, x.binds.length]), [["Panels", "Clipboard history", 1], ["Workspaces", "Focus the next workspace", 2], ["Other", "Unnamed keys", 2]]);
    assert.deepEqual(K.sections(r), ["Panels", "Workspaces", "Other"]);
    assert.equal(K.rowSubtitle(r[1]), "a.lua:1 and 1 more");
    assert.equal(K.rowSubtitle(r[2]), "Your config, where no line names it (a loop, or bound by hand)");
    assert.equal(K.editable(r[0]), LIST[0]);
    assert.equal(K.editable(r[1]), null);
    const t = K.rows(LIST.slice(1, 3));
    assert.equal(K.editable({ binds: [LIST[1], LIST[2]] }), LIST[2]);
    assert.deepEqual(t.map(x => x.name), ["Run ghostty", "Terminal"]);
});

test("app shortcuts: the portal's, Drift's own left out", () => {
    const list = K.appShortcuts([
        { name: "driftdock:report", description: "" },
        { name: "org.mumble.Mumble:ptt", description: "Push to talk" },
        { name: "com.obsproject.Studio:record", description: "" },
        { name: "nocolon", description: "x" },
        null,
    ]);
    assert.deepEqual(JSON.parse(JSON.stringify(list)), [
        { id: "com.obsproject.Studio:record", app: "com.obsproject.Studio", name: "record", description: "" },
        { id: "org.mumble.Mumble:ptt", app: "org.mumble.Mumble", name: "ptt", description: "Push to talk" },
    ]);
    assert.equal(K.appShortcuts("not a list").length, 0);
    assert.equal(K.isShortcut("driftbar:popout"), false);
    assert.equal(K.isShortcut("app:"), false);
    assert.equal(K.problem({ key: "SUPER + T", action: "appShortcut", arg: "" }), "Pick an app's shortcut");
    assert.equal(K.problem({ key: "SUPER + T", action: "appShortcut", arg: "org.mumble.Mumble:ptt" }), "");
    assert.equal(K.describe({ action: "appShortcut", arg: "org.mumble.Mumble:ptt" }, "Push to talk"), "Push to talk");
    assert.equal(K.describe({ action: "appShortcut", arg: "org.mumble.Mumble:ptt" }), "org.mumble.Mumble shortcut ptt");
    assert.equal(K.action("appShortcut").kind, "App");
});

test("the welcome page's keys are named as Drift's own list names them", () => {
    const own = JSON.parse(readFileSync(new URL("../../parts/keys/drift-keys.json", import.meta.url), "utf8")).map(k => K.name(k));
    for (const names of [K.LAUNCHER, K.SETTINGS, K.OVERVIEW])
        assert.ok(own.includes(names[0]), names[0]);
    const binds = [{ key: "Super+Space", description: "launcher" }, { key: "Super+V", description: "clipboard history" }];
    assert.deepEqual(K.capsOf(binds, K.LAUNCHER), [["Super", "Space"]]);
    assert.deepEqual(K.capsOf(binds, K.SETTINGS), []);
});
