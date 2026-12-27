.pragma library

// Window Rules' logic (the page parts/rules/Settings.qml; tests/unit/rules.test.mjs). A rule as stored:
// { app, title, place, size, center, workspace, monitor, pin, opaque } (defaults.js). The checks are
// parts/rules/apply.py `problem`'s (tests/unit/test_rules.py holds the two equal).

var PLACES = [
    { value: "", label: "As the app opens" },
    { value: "float", label: "Float" },
    { value: "tile", label: "Tile" }
];
// A floating window's size: a share of its monitor (apply.py SIZES).
var SIZES = [
    { value: "", label: "The app's own" },
    { value: "small", label: "Small" },
    { value: "medium", label: "Medium" },
    { value: "large", label: "Large" }
];

var APP = /^[^\x00-\x1f\x7f"'\\]{1,120}$/;
var TITLE = /^[^\x00-\x1f\x7f"'\\]{0,120}$/;
var WORKSPACE = /^[\w.+-]{0,32}$/;
var MONITOR = /^[^\x00-\x1f\x7f"'\\]{0,200}$/;

// A new rule for the window class `app`: floating and centred, the most asked-for rule.
function fresh(app) {
    return { app: app || "", title: "", place: "float", size: "", center: true, workspace: "", monitor: "", pin: false, opaque: false };
}

// `r` with every field there (an older or hand-written entry).
function form(r) {
    return Object.assign(fresh(""), { place: "" }, r || {});
}

function text(v) {
    return typeof v === "string" ? v.trim() : v;
}

// Does the usable rule `r` do anything?
function doesSomething(r) {
    return r.place !== "" || text(r.workspace) !== "" || text(r.monitor) !== "" || r.pin === true || r.opaque === true;
}

// Why `r` can't be stored or applied, in words for the page; "" if it can.
function problem(r) {
    if (!r || typeof r !== "object")
        return "Not a rule";
    if (typeof r.app !== "string" || !APP.test(r.app.trim()))
        return "Pick an app";
    if (typeof (r.title ?? "") !== "string" || !TITLE.test(text(r.title ?? "")))
        return "The title can't have quotes or a backslash";
    if (typeof (r.workspace ?? "") !== "string" || !WORKSPACE.test(text(r.workspace ?? "")))
        return "A workspace is a number or a name without spaces";
    if (typeof (r.monitor ?? "") !== "string" || !MONITOR.test(text(r.monitor ?? "")))
        return "Not a monitor";
    if (!PLACES.some(function (p) { return p.value === (r.place ?? ""); }))
        return "Not a choice: " + r.place;
    if (!SIZES.some(function (s) { return s.value === (r.size ?? ""); }))
        return "Not a size: " + r.size;
    if (["center", "pin", "opaque"].some(function (k) { return typeof (r[k] ?? false) !== "boolean"; }))
        return "A switch is neither on nor off";
    if (!doesSomething(form(r)))
        return "Pick what it does";
    return "";
}

function labelOf(list, value) {
    var hit = list.filter(function (x) { return x.value === value; })[0];
    return hit ? hit.label : value;
}

// What a rule does, one line: "Float · Medium · Centre · Workspace 3 · ZEN PZ270Q". `screens`:
// [{ desc, label }] of the connected monitors (monitors.js connected()).
function subtitle(r, screens) {
    var f = form(r);
    var out = [];
    if (text(f.title) !== "")
        out.push("Title has " + text(f.title));
    if (f.place !== "")
        out.push(labelOf(PLACES, f.place));
    if (f.place === "float" && f.size !== "")
        out.push(labelOf(SIZES, f.size));
    if (f.place === "float" && f.center)
        out.push("Centre");
    if (text(f.workspace) !== "")
        out.push("Workspace " + text(f.workspace));
    if (text(f.monitor) !== "")
        out.push(screenLabel(text(f.monitor), screens));
    if (f.pin)
        out.push("Pinned");
    if (f.opaque)
        out.push("Never see-through");
    return out.join("  ·  ");
}

// A monitor's name for its description: the connected one's label, else the description itself.
function screenLabel(desc, screens) {
    var hit = (screens || []).filter(function (s) { return s.desc === desc || s.desc.indexOf(desc) === 0; })[0];
    return hit ? hit.label : desc + " (not connected)";
}

// The "Monitor" choices: any, each connected monitor, and the stored one when it is not connected.
function screenChoices(screens, stored) {
    var out = [{ desc: "", label: "Any" }];
    (screens || []).forEach(function (s) {
        if (!out.some(function (o) { return o.desc === s.desc; }))
            out.push({ desc: s.desc, label: s.label });
    });
    if (stored && !out.some(function (o) { return o.desc.indexOf(stored) === 0; }))
        out.push({ desc: stored, label: stored + " (not connected)" });
    return out;
}

// The apps to pick from for the search text `q`: open windows first (their class as Hyprland has
// it), then installed apps (StartupWMClass, else the desktop id: what Wayland apps use). clients:
// [{ class, title }]; apps: [{ id, name, startupClass, noDisplay }]. [{ app, name, open }], at most 8.
function appChoices(q, clients, apps) {
    var query = (q || "").trim().toLowerCase();
    if (query === "")
        return [];
    var out = [];
    var seen = {};
    function add(app, name, open) {
        if (!app || seen[app.toLowerCase()] || !APP.test(app))
            return;
        if (app.toLowerCase().indexOf(query) < 0 && (name || "").toLowerCase().indexOf(query) < 0)
            return;
        seen[app.toLowerCase()] = true;
        out.push({ app: app, name: name || app, open: open });
    }
    (clients || []).forEach(function (c) { add(c["class"], c.title, true); });
    (apps || []).filter(function (a) { return !a.noDisplay; }).forEach(function (a) { add(a.startupClass || a.id, a.name, false); });
    return out.slice(0, 8);
}

// The list with entry `index` replaced by `r` (-1: `r` added at the end).
function put(list, index, r) {
    var out = (list || []).slice();
    if (index >= 0 && index < out.length)
        out[index] = r;
    else
        out.push(r);
    return out;
}

function removeAt(list, index) {
    return (list || []).filter(function (x, n) { return n !== index; });
}

// The stored rules that can't be used, for the note at the top of the page: ["Rule 2: Pick an app"].
function broken(list) {
    var out = [];
    (Array.isArray(list) ? list : []).forEach(function (r, n) {
        var why = problem(r);
        if (why !== "")
            out.push("Rule " + (n + 1) + ": " + why);
    });
    return out;
}
