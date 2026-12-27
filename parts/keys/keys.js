.pragma library

// Settings → Keys without QML (tests/unit/keys.test.mjs): a pressed key as Hyprland names it, the
// actions a key can have, the list `drift keys --json` gives filtered by a search, the page's own
// keys changed. ES5 only: QML imports it.

// Modifiers as they are stored (parts/keys/apply.py MODS) and as people read them.
var MODS = ["SUPER", "SHIFT", "CTRL", "ALT"];
var SHOWN = { SUPER: "Super", CTRL: "Ctrl", ALT: "Alt", SHIFT: "Shift" };
var SHOWN_ORDER = ["SUPER", "CTRL", "ALT", "SHIFT"];
// Hyprland's modmask bits (bin/drift_lib/keys.py MASKS) and the keysyms it lists under another name.
var BITS = { SUPER: 64, SHIFT: 1, CTRL: 4, ALT: 8 };
var SAME = { next: "page_down", prior: "page_up" };
// Qt key codes -> keysym names Hyprland binds by. Letters, F keys and the number row are worked out.
var NAMED = {
    0x01000000: "Escape", 0x01000001: "Tab", 0x01000002: "Tab", 0x01000003: "BackSpace", 0x01000004: "Return",
    0x01000005: "KP_Enter", 0x01000006: "Insert", 0x01000007: "Delete", 0x01000008: "Pause", 0x01000009: "Print",
    0x01000010: "Home", 0x01000011: "End", 0x01000012: "left", 0x01000013: "up", 0x01000014: "right",
    0x01000015: "down", 0x01000016: "Page_Up", 0x01000017: "Page_Down", 0x20: "space",
    0x01000070: "XF86AudioLowerVolume", 0x01000071: "XF86AudioMute", 0x01000072: "XF86AudioRaiseVolume",
    0x01000080: "XF86AudioPlay", 0x01000081: "XF86AudioStop", 0x01000082: "XF86AudioPrev", 0x01000083: "XF86AudioNext",
    0x01000085: "XF86AudioPause", 0x01000086: "XF86AudioPlay", 0x010000b2: "XF86MonBrightnessUp", 0x010000b3: "XF86MonBrightnessDown"
};
// Punctuation without Shift: the keysym of the key itself.
var PUNCT = {
    0x2c: "comma", 0x2e: "period", 0x2d: "minus", 0x2f: "slash", 0x3b: "semicolon", 0x3d: "equal",
    0x5b: "bracketleft", 0x5c: "backslash", 0x5d: "bracketright", 0x27: "apostrophe", 0x60: "grave",
    0x23: "numbersign", 0x2b: "plus", 0x3c: "less"
};
// Modifier keys alone: no key yet, only the modifiers they set.
var MODIFIER_KEYS = [0x01000020, 0x01000021, 0x01000022, 0x01000023, 0x01000053, 0x01000054, 0x01001103];
// Qt's modifier flags -> ours (Super arrives as Meta on Wayland).
var FLAGS = [[0x10000000, "SUPER"], [0x04000000, "CTRL"], [0x08000000, "ALT"], [0x02000000, "SHIFT"]];
// Names for people (bin/drift_lib/keys.py NAMES, the ones a key on the page can have).
var NAMES = {
    comma: ",", period: ".", minus: "-", equal: "=", slash: "/", space: "Space", Page_Down: "Page Down", Page_Up: "Page Up",
    Escape: "Esc", BackSpace: "Backspace", mouse_down: "wheel down", mouse_up: "wheel up",
    XF86AudioRaiseVolume: "Volume up", XF86AudioLowerVolume: "Volume down", XF86AudioMute: "Mute",
    XF86AudioPlay: "Play", XF86AudioPause: "Pause", XF86AudioPrev: "Previous track", XF86AudioNext: "Next track",
    XF86MonBrightnessUp: "Brightness up", XF86MonBrightnessDown: "Brightness down"
};

// The modifiers Qt's flags hold, as ["SUPER", …].
function modsOf(flags) {
    var out = [];
    FLAGS.forEach(function (f) {
        if (flags & f[0])
            out.push(f[1]);
    });
    return out;
}

// A key press as { key, mods }: key "" for a modifier alone (mods still set). `code` is the xkb
// keycode Qt reports (nativeScanCode). The number row goes by its keycode (10…19 are 1…0 on every
// PC layout), and punctuation typed with Shift by "code:<n>": Hyprland matches the key without its
// modifiers, so "SHIFT + slash" would never fire on a layout where / needs Shift.
function fromEvent(key, code, flags) {
    var mods = modsOf(flags);
    if (MODIFIER_KEYS.indexOf(key) >= 0)
        return { key: "", mods: mods };
    if (code >= 10 && code <= 19)
        return { key: String((code - 9) % 10), mods: mods };
    if (key >= 0x41 && key <= 0x5a)
        return { key: String.fromCharCode(key), mods: mods };
    if (key >= 0x01000030 && key <= 0x01000047)
        return { key: "F" + (key - 0x01000030 + 1), mods: mods };
    if (NAMED[key] !== undefined)
        return { key: NAMED[key], mods: mods };
    if (PUNCT[key] !== undefined && mods.indexOf("SHIFT") < 0)
        return { key: PUNCT[key], mods: mods };
    if (code > 0)
        return { key: "code:" + code, mods: mods };
    return { key: "", mods: mods };
}

// { key, mods } -> "SUPER + SHIFT + B", the spelling the page stores; "" without a key.
function spec(k) {
    if (!k || !k.key)
        return "";
    return MODS.filter(function (m) { return k.mods.indexOf(m) >= 0; }).concat([k.key]).join(" + ");
}

// "SUPER + SHIFT + b" -> { key: "B", mods: ["SUPER", "SHIFT"] }.
function parse(text) {
    var mods = [], key = "";
    String(text || "").split("+").forEach(function (p) {
        p = p.trim();
        var up = p.toUpperCase() === "CONTROL" ? "CTRL" : p.toUpperCase();
        if (MODS.indexOf(up) >= 0) {
            if (mods.indexOf(up) < 0)
                mods.push(up);
        } else if (p !== "") {
            key = /^[a-z]$/i.test(p) ? p.toUpperCase() : p;
        }
    });
    return { key: key, mods: mods };
}

// A key for people: "Super+Shift+B" (modifiers in the order Super, Ctrl, Alt, Shift).
function shown(k) {
    if (typeof k === "string")
        k = parse(k);
    if (!k || (!k.key && k.mods.length === 0))
        return "";
    var mods = SHOWN_ORDER.filter(function (m) { return k.mods.indexOf(m) >= 0; }).map(function (m) { return SHOWN[m]; });
    return mods.concat(k.key ? [NAMES[k.key] || k.key] : []).join("+");
}

// One spelling for a key, the ids of `drift keys --json`: "65:b".
function keyId(k) {
    if (typeof k === "string")
        k = parse(k);
    var mask = 0;
    k.mods.forEach(function (m) { mask += BITS[m]; });
    var key = k.key.toLowerCase();
    return mask + ":" + (SAME[key] || key);
}

// What a key can do. `kind` groups them on the page; `arg` says what the action needs: "" nothing,
// "app" an installed app, "command" a command line, "workspace" a workspace id or name, "shortcut"
// a shortcut an app registered through the portal ("<app id>:<name>", `hyprctl globalshortcuts`). The ids are
// parts/keys/apply.py ACTIONS and hypr/drift/keys.lua's (tests/unit/test_keys.py).
var kinds = ["App", "Command", "Drift", "Window", "Workspace", "Nothing"];
var actions = [
    { id: "app", kind: "App", name: "Open an app", arg: "app" },
    { id: "appShortcut", kind: "App", name: "App shortcut", arg: "shortcut" },
    { id: "command", kind: "Command", name: "Run a command", arg: "command" },
    { id: "launcher", kind: "Drift", name: "Launcher", arg: "" },
    { id: "overview", kind: "Drift", name: "Overview", arg: "" },
    { id: "clipboard", kind: "Drift", name: "Clipboard", arg: "" },
    { id: "notifications", kind: "Drift", name: "Notifications", arg: "" },
    { id: "power", kind: "Drift", name: "Power menu", arg: "" },
    { id: "settings", kind: "Drift", name: "Settings", arg: "" },
    { id: "lock", kind: "Drift", name: "Lock screen", arg: "" },
    { id: "close", kind: "Window", name: "Close", arg: "" },
    { id: "float", kind: "Window", name: "Float", arg: "" },
    { id: "fullscreen", kind: "Window", name: "Fullscreen", arg: "" },
    { id: "maximize", kind: "Window", name: "Maximise", arg: "" },
    { id: "pin", kind: "Window", name: "Pin", arg: "" },
    { id: "scratchpad", kind: "Window", name: "Show scratchpad", arg: "" },
    { id: "moveToScratchpad", kind: "Window", name: "Move to scratchpad", arg: "" },
    { id: "workspace", kind: "Workspace", name: "Go to", arg: "workspace" },
    { id: "moveToWorkspace", kind: "Workspace", name: "Move the window to", arg: "workspace" },
    { id: "none", kind: "Nothing", name: "Nothing", arg: "" }
];

function action(id) {
    for (var i = 0; i < actions.length; i++)
        if (actions[i].id === id)
            return actions[i];
    return null;
}

function ofKind(kind) {
    return actions.filter(function (a) { return a.kind === kind; });
}

// A description for a key that was given none: what it does, in words ("Firefox", "run foot").
// `appName` is the app's name for an "app" key.
function describe(b, appName) {
    var a = action(b.action);
    if (!a)
        return "";
    if (a.id === "app")
        return appName || b.arg;
    if (a.id === "appShortcut")
        return appName || shortcutName(b.arg);
    if (a.id === "command")
        return "run " + b.arg;
    if (a.id === "none")
        return "";
    if (a.id === "scratchpad")
        return "show the scratchpad";
    if (a.id === "moveToScratchpad")
        return "move window to the scratchpad";
    if (a.kind === "Window")
        return a.name.toLowerCase() + " window";
    if (a.kind === "Workspace")
        return (a.id === "workspace" ? "workspace " : "window to workspace ") + b.arg;
    return a.name.toLowerCase();
}

// The description the user typed for the stored key `b`: "" when it is the one `describe` makes (a key
// saved by an older version stored that text), so it follows the action after an edit. `appName` as there.
function typed(b, appName) {
    var d = (b && b.description || "").trim();
    return d === describe(b, appName) || (b.action === "app" && d === b.arg) ? "" : d;
}

// App shortcuts: the ones apps registered through the portal, from `hyprctl globalshortcuts -j`
// ([{name: "<app id>:<id>", description}]). Drift's own (driftbar:…, driftdock:…) are left out: they
// are the "Drift" actions. [{id, app, name, description}], by app and description.
function isShortcut(id) {
    var s = String(id || "");
    var i = s.indexOf(":");
    return i > 0 && i < s.length - 1 && s.indexOf("drift") !== 0 && !/[\x00-\x1f\x7f]/.test(s);
}
function shortcutName(id) {
    var s = String(id || "");
    var i = s.indexOf(":");
    return i > 0 ? s.slice(0, i) + " shortcut " + s.slice(i + 1) : s;
}
function appShortcuts(list) {
    return (Array.isArray(list) ? list : []).filter(function (s) {
        return s && isShortcut(s.name);
    }).map(function (s) {
        var i = s.name.indexOf(":");
        return { id: s.name, app: s.name.slice(0, i), name: s.name.slice(i + 1), description: String(s.description || "") };
    }).sort(function (a, b) {
        return a.app.localeCompare(b.app) || (a.description || a.name).localeCompare(b.description || b.name);
    });
}

// What is missing before a key can be saved: "" when nothing.
function problem(b) {
    if (!b.key)
        return "Press a key first";
    var a = action(b.action);
    if (!a)
        return "Pick what the key does";
    if (a.arg === "app" && !b.arg)
        return "Pick an app";
    if (a.arg === "shortcut" && !isShortcut(b.arg))
        return "Pick an app's shortcut";
    if (a.arg === "command" && !String(b.arg).trim())
        return "Enter a command";
    if (a.arg === "workspace" && !/^[\w.+-]{1,32}$/.test(String(b.arg)))
        return "Enter a workspace: a number like 3 or a name like web";
    return "";
}

// The page's list with entry `index` (-1: a new one) set to `b`; another entry with the same key
// goes (the page has one entry per key).
function put(list, index, b) {
    var id = keyId(b.key);
    var out = [];
    (list || []).forEach(function (x, n) {
        if (n !== index && keyId(x.key) !== id)
            out.push(x);
        else if (n === index)
            out.push(b);
    });
    if (index < 0 || index >= (list || []).length)
        out.push(b);
    return out;
}

function removeAt(list, index) {
    return (list || []).filter(function (x, n) { return n !== index; });
}

// The other binds of the same key in `drift keys --json`'s list, apart from the page's own entry:
// what a new or changed key would meet. [{ source, description, where }]
function clashes(binds, key, ownIndex) {
    if (!key)
        return [];
    var id = keyId(key);
    return (binds || []).filter(function (b) {
        return b.id === id && !(b.source === "page" && b.page === ownIndex);
    });
}

// The list filtered by a search over the key, its function, its description, what it does and
// where it comes from; every word must match.
function filter(binds, query) {
    var words = String(query || "").toLowerCase().split(/\s+/).filter(function (w) { return w !== ""; });
    if (words.length === 0)
        return binds || [];
    return (binds || []).filter(function (b) {
        var text = [b.key, b.spec, caps(b).join(" "), name(b), b.description, b.what, b.where, category(b)].join(" ").toLowerCase();
        return words.every(function (w) { return text.indexOf(w) >= 0; });
    });
}

// ---- One row per function ----
// The categories as section headers, in this order: Drift's own groups (drift.section in
// hypr/drift/, bin/drift_lib/keys.py SECTIONS), then "Other" for a key of yours no category fits.
var CATEGORIES = ["Panels", "Windows", "Workspaces", "Apps", "Media", "Screenshots", "Accessibility", "Session", "Laptop", "Other"];
// A key of yours (added here or in your own Lua) by what it does: [test on `what`, category].
var GUESS = [
    [/workspace/i, "Workspaces"],
    [/^(app|command|run) |\bexec\b/, "Apps"],
    [/^(close|float|fullscreen|maximize|pin)$|\bwindow\b|^group\.|^layout\(/, "Windows"],
    [/^(launcher|overview|clipboard|notifications|power|settings)$/, "Panels"],
    [/XF86Audio|wpctl|playerctl|pactl/, "Media"],
    [/grim|screenshot|hyprshot|slurp/, "Screenshots"],
    [/^lock$|^exit\(|dpms|hyprlock|loginctl|systemctl/, "Session"]
];

// The category a key is listed under: Drift's group for Drift's keys, a guess from what it does
// for yours.
function category(b) {
    if (b.section && b.section !== "Yours")
        return b.section;
    var what = String(b.what || "");
    for (var i = 0; i < GUESS.length; i++)
        if (GUESS[i][0].test(what))
            return GUESS[i][1];
    return "Other";
}

// "focus({ workspace = \"e+1\" })" -> "Focus next workspace": a line of your Lua in words, short
//: a command by its program's name, numbers that say how much, no toggle/set.
function words(what) {
    var w = String(what || "").trim();
    var run = /^run\s+(\S+)/.exec(w);
    if (run)
        return "Run " + run[1].replace(/^.*\//, "");
    var m = /^([\w.]+)\(([\s\S]*)\)$/.exec(w);
    if (!m)
        return w.length > 48 ? w.slice(0, 47) + "…" : w;
    var path = m[1].split(".");
    var head = path.length > 1 ? [path[path.length - 1]].concat(path.slice(0, -1)) : path;
    var args = [], re = /(?:(\w+)\s*=\s*)?(?:"([^"]*)"|(-?\d+(?:\.\d+)?))/g, a;
    while ((a = re.exec(m[2])) !== null) {
        var k = a[1] || "", v = a[2] !== undefined ? a[2] : a[3];
        if (k === "action" || (a[3] !== undefined && Number(v) === 0)) // toggle, set: how, not what
            continue;
        if (k === "workspace" && /^[er]?\+1$/.test(v))
            args.push("to the next workspace");
        else if (k === "workspace" && /^[er]?-1$/.test(v))
            args.push("to the previous workspace");
        else
            args.push(k && k !== "mode" ? k + " " + v : v);
    }
    var out = head.concat(args).join(" ").replace(/\s+/g, " ").trim();
    out = out.replace(/^focus to the /, "focus the ");
    return out.charAt(0).toUpperCase() + out.slice(1);
}

// What a key does, for its row: its description, else your line in words, else "Unnamed key".
function name(b) {
    var d = String(b.description || "").trim();
    if (d !== "")
        return d.charAt(0).toUpperCase() + d.slice(1);
    var w = words(b.what);
    return w !== "" ? w : "Unnamed key";
}

// Key names people read on a cap (bin/drift_lib/keys.py NAMES covers the rest).
var CAP = { up: "↑", down: "↓", left: "←", right: "→", bracketleft: "[", bracketright: "]", Return: "Enter", Print: "Print", Tab: "Tab", TAB: "Tab", Delete: "Del", BackSpace: "Backspace" };

// The caps of a key as people read them: "Super+Shift+S" -> ["Super", "Shift", "S"]; a tap
// ("Super (tap)") is one cap, a mouse action ("drag") the last.
function caps(b) {
    var s = typeof b === "string" ? b : String(b.key || "");
    var out = [], m;
    while ((m = /^(Super|Ctrl|Alt|Shift)\+(.+)$/.exec(s)) !== null) {
        out.push(m[1]);
        s = m[2];
    }
    if (s === "")
        return out;
    s = s.replace(/ \(tap\)$/, "");
    out.push(CAP[s] || (s.length === 1 ? s.toUpperCase() : s));
    return out;
}

// The names (`name`) of the keys the welcome page shows: Drift's own, then what a key added on the
// page is called (`describe`). tests/unit/keys.test.mjs holds the first ones to drift-keys.json.
var LAUNCHER = ["Launcher (tap Super)", "Launcher"];
var SETTINGS = ["Drift settings", "Settings"];
var OVERVIEW = ["Every key (Settings → Keys)"];
// The caps of every key in `binds` whose name is one of `names`: [["Super", ","], …].
function capsOf(binds, names) {
    return (binds || []).filter(function (b) { return names.indexOf(name(b)) >= 0; }).map(caps);
}

// The rows of the page: one per function and category, its keys together, in category order and
// then as listed. [{ id, section, name, binds: [b] }]; keys without a name (a loop in your Lua)
// share one row, "Unnamed keys" (fifty rows of "Unnamed key" said nothing).
function rows(binds) {
    var out = [], at = {};
    (binds || []).forEach(function (b) {
        var c = category(b), n = name(b);
        var id = c + "|" + n;
        if (at[id] === undefined) {
            at[id] = out.length;
            out.push({ id: id, section: c, name: n, binds: [] });
        }
        out[at[id]].binds.push(b);
    });
    out.forEach(function (r) {
        if (r.name === "Unnamed key" && r.binds.length > 1)
            r.name = "Unnamed keys";
    });
    return out.map(function (r, n) { return [r, n]; }).sort(function (x, y) {
        var a = CATEGORIES.indexOf(x[0].section), b = CATEGORIES.indexOf(y[0].section);
        return a - b || x[1] - y[1];
    }).map(function (x) { return x[0]; });
}

// The categories present in `rows`, in their order: ["Panels", …].
function sections(rowsOrBinds) {
    var out = [];
    (rowsOrBinds || []).forEach(function (r) {
        var s = r.binds ? r.section : category(r);
        if (out.indexOf(s) < 0)
            out.push(s);
    });
    return out;
}

// The bind a click on a row edits: one added here first, then Drift's; null for keys only your
// own Lua has (they are changed there).
function editable(row) {
    var page = row.binds.filter(function (b) { return b.source === "page"; })[0];
    return page || row.binds.filter(function (b) { return b.source === "drift"; })[0] || null;
}

// Where a key comes from, under its row (Drift's say nothing): your file and line, or "Added here".
function subtitle(b) {
    var parts = [];
    if (b.source === "page")
        parts.push("Added here");
    else if (b.source === "config")
        parts.push(String(b.where).replace(/^.*\//, ""));
    else if (b.source === "other")
        parts.push("Your config, where no line names it (a loop, or bound by hand)");
    return parts.join("  ·  ");
}

// A row's second line: where its keys come from, each place once.
function rowSubtitle(row) {
    var out = [];
    row.binds.forEach(function (b) {
        var s = subtitle(b);
        if (s !== "" && out.indexOf(s) < 0)
            out.push(s);
    });
    // One muted line: the first place, then how many more.
    return out.length > 1 ? out[0] + " and " + (out.length - 1) + " more" : out.join("");
}
