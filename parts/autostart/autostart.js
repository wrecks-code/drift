.pragma library

// Settings → Autostart as pure functions (tests/unit/autostart.test.mjs). An entry is what
// `drift-autostart list` gives: { on, name, waits: ["network", "delay 5", …], place: null,
// { class, screen } or { class, workspace } (an older line written by hand), command }. An app is an
// installed one: { id, name, icon, startupClass, categories, command (its Exec as a list) }. Every
// change on the page is one `drift-autostart edit` of what changed; the waits keep their order.

var SIMPLE = ["notifications", "network", "tray"];
// Programs that run something else: their name says nothing about the app.
var RUNNERS = ["", "env", "sh", "bash", "sleep", "python3", "java", "wine", "electron", "hyprctl", "systemctl"];
var HIDDEN_START = /^--?(start-in-tray|start-minimized|startminimized|minimi[sz]ed|hidden|hide|silent|background|tray|autostart)$/;

// The program a shell line runs: past `env`, `exec` and assignments, without its folder; "" for a
// line that starts with something else (`L=…; grep …`).
function programOf(command) {
    var words = String(command || "").trim().split(/\s+/);
    while (words.length && (/^(env|exec)$/.test(words[0]) || /^\w+=[^;]*$/.test(words[0])))
        words.shift();
    var word = (words[0] || "").replace(/^["']|["']$/g, "");
    return /^[\w@%+.\/-]+$/.test(word) ? word.split("/").pop() : "";
}

// The desktop id a line starts by itself (`gtk-launch <id>`, `flatpak run <id>`), or "".
function idOf(command) {
    var m = /^\s*gtk-launch\s+(\S+)/.exec(command || "") || /^\s*flatpak\s+run\s+(?:-\S+\s+)*(\S+)/.exec(command || "");
    return m ? m[1].replace(/\.desktop$/, "") : "";
}

// The installed app an entry starts: by its desktop id, its name, or its program; null for a script.
function appOf(entry, apps) {
    var id = idOf(entry.command), program = programOf(entry.command), name = String(entry.name || "").toLowerCase();
    var by = function (test) {
        return (apps || []).filter(test).sort(function (a, b) { return a.command.length - b.command.length; })[0];
    };
    var known = !id && RUNNERS.indexOf(program) < 0;
    return (id && by(function (a) { return a.id === id; })) || by(function (a) { return a.name.toLowerCase() === name; })
        || (known && by(function (a) { return a.id === program || a.startupClass === program; }))
        || (known && by(function (a) { return programOf(a.command.join(" ")) === program; })) || null;
}

// The class of the window an entry opens: what its line says, else the app's (StartupWMClass or its
// id, what Wayland apps use), else its program. "" for a script: it has no window to place.
function classOf(entry, app) {
    var program = programOf(entry.command);
    return (entry.place || {})["class"] || (app ? app.startupClass || app.id : "") || idOf(entry.command)
        || (RUNNERS.indexOf(program) < 0 ? program : "");
}

// What a new app waits for: notifications (Chromium, Electron and Firefox look for them only once,
// at their start), the network when it is an app for it, the tray when it starts hidden or sits there.
function waitsFor(app) {
    var has = function (list) { return (app.categories || []).some(function (c) { return list.indexOf(c) >= 0; }); };
    var waits = ["notifications"];
    if (has(["Network", "WebBrowser", "Email", "InstantMessaging", "Chat"]))
        waits.push("network");
    if (has(["InstantMessaging", "Chat", "Telephony", "FileTransfer", "P2P"]) || (app.command || []).some(function (w) { return HIDDEN_START.test(w); }))
        waits.push("tray");
    return waits;
}

function withWait(waits, kind, on) {
    var rest = waits.filter(function (w) { return w !== kind; });
    if (!on || rest.length < waits.length)
        return on ? waits : rest;
    // After the last of the plain waits that go before it, else first.
    var at = 0;
    rest.forEach(function (w, i) {
        var n = SIMPLE.indexOf(w);
        if (n >= 0 && n < SIMPLE.indexOf(kind))
            at = i + 1;
    });
    return rest.slice(0, at).concat([kind], rest.slice(at));
}

var DELAY = /^delay\s+(\S+)$/;
// The seconds of the first delay as text, "" without one.
function delayOf(waits) {
    var d = waits.filter(function (w) { return DELAY.test(w); })[0];
    return d ? DELAY.exec(d)[1] : "";
}
function withDelay(waits, seconds) {
    var at = waits.findIndex(function (w) { return DELAY.test(w); });
    var now = Number(seconds) > 0 ? ["delay " + String(seconds).trim()] : [];
    return at < 0 ? waits.concat(now) : waits.slice(0, at).concat(now, waits.slice(at + 1));
}

// The waits the page has no control for (`window …`, `monitor …`, a second delay).
function otherWaits(waits) {
    var first = waits.findIndex(function (w) { return DELAY.test(w); });
    return waits.filter(function (w, i) { return SIMPLE.indexOf(w) < 0 && i !== first; });
}

// The waits column (`--waits`): the waits, then where its window goes.
function column(waits, place) {
    var where = !place ? [] : place.screen ? ["screen " + place["class"] + " on " + place.screen] : ["place " + place["class"] + " on " + place.workspace];
    return waits.concat(where).join(", ");
}

// A name as drift-autostart stores it, and what is wrong with a new one ("" when nothing is).
function cleanName(name) {
    return String(name).replace(/\|/g, " ").replace(/\s+/g, " ").replace(/^[\s#]+/, "").trim();
}
function nameProblem(name, own, entries) {
    var n = cleanName(name);
    if (n === "")
        return "A name is needed";
    return n !== own && entries.some(function (e) { return e.name === n; }) ? "Another entry has this name" : "";
}

// The line under an app: where its window opens, when that is set. choices: Mon.singleChoices, pick:
// Mon.singlePick of the stored monitor.
function whereLine(place, choices, pick) {
    if (!place)
        return "";
    if (place.workspace)
        return "Opens on workspace " + place.workspace;
    var c = choices.filter(function (o) { return o.desc === pick.value; })[0];
    return "Opens on " + (c ? c.label : place.screen + " (not connected)");
}

// One list of the user's entries and the installed apps' own, by name: [{ key, name, on, entry or
// installed }].
function items(entries, installed) {
    return entries.map(function (e) { return { key: "own:" + e.name, name: e.name, on: e.on, entry: e }; })
        .concat(installed.map(function (e) { return { key: "app:" + e.id, name: e.name, on: e.on, installed: e }; }))
        .sort(function (a, b) { return a.name.toLowerCase().localeCompare(b.name.toLowerCase()); });
}

// The installed entry that belongs to an app picked to be added (the same file name or name): it is
// switched on instead of starting the app twice.
function ownStart(app, installed) {
    return installed.filter(function (e) { return e.id === app.id + ".desktop" || e.name === app.name; })[0] || null;
}

// The desktop ids "Add app" leaves out: apps that are in the list already (a line of another name
// that only runs the same program, a web app in the browser, does not count).
function taken(entries, installed, apps) {
    var ids = [];
    entries.forEach(function (e) {
        var app = appOf(e, apps);
        if (app && (idOf(e.command) === app.id || app.name === e.name))
            ids.push(app.id);
    });
    (apps || []).forEach(function (a) {
        var own = ownStart(a, installed);
        if (own && own.on)
            ids.push(a.id);
    });
    return ids;
}
