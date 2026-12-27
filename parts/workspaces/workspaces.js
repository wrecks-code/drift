.pragma library

// drift · Workspaces page: the monitor list in settings.json (driftWorkspaces.monitors) and the
// connected monitors from Hyprland, as pure functions. Mirrors parts/workspaces/apply.py and
// hypr/drift/workspaces.lua: block n has BLOCK ids from (n - 1) * STRIDE + 1, a monitor is matched
// by the start of its description. BLOCK, STRIDE and DEFAULT are set here only: apply.py
// reads these three lines (keep their form) and writes them into workspaces-settings.lua for Hyprland.

var BLOCK = 50;
var STRIDE = 100;
var DEFAULT = 21;
var MAX_MONITORS = 9;

function noPrefix(desc) {
    desc = String(desc ?? "");
    return desc.startsWith("desc:") ? desc.slice(5) : desc;
}

// The description a monitor goes by: hyprctl's, without the " (DP-1)" it may end with.
function descOf(mon) {
    const d = String(mon.description ?? "");
    const tail = ` (${mon.name})`;
    return d.endsWith(tail) ? d.slice(0, -tail.length) : d;
}

// Connected, enabled monitors with a description: [{ desc, name, label }], left to right.
function connected(monitors) {
    return (monitors ?? []).filter(m => !m.disabled && descOf(m) !== "")
        .map(m => ({ desc: descOf(m), name: m.name, label: m.model || m.name, x: m.x ?? 0, y: m.y ?? 0 }))
        .sort((a, b) => a.x - b.x || a.y - b.y);
}

// The stored list as entries with every field; unknown fields stay, so saving never drops them.
function entries(raw) {
    const out = [];
    for (const e of Array.isArray(raw) ? raw : []) {
        if (!e || typeof e !== "object" || typeof e.desc !== "string" || noPrefix(e.desc).trim() === "")
            continue;
        const def = Number(e.default);
        out.push(Object.assign({}, e, {
            desc: noPrefix(e.desc).trim(),
            default: Number.isFinite(def) && def >= 1 && def <= BLOCK ? Math.round(def) : DEFAULT,
            names: Array.isArray(e.names) ? e.names.filter(n => typeof n === "string") : [],
            namesBefore: Array.isArray(e.namesBefore) ? e.namesBefore.filter(n => typeof n === "string") : [],
            keep: Array.isArray(e.keep) ? e.keep.filter(n => typeof n === "string") : [],
            persistent: e.persistent === true
        }));
    }
    return out;
}

// Stored entries the page can't show (no usable desc): kept as they are when the list is saved.
function leftover(raw) {
    return (Array.isArray(raw) ? raw : []).filter(e => !(e && typeof e === "object" && typeof e.desc === "string" && noPrefix(e.desc).trim() !== ""));
}

function matches(entry, mon) {
    return mon.desc.startsWith(entry.desc);
}

function monitorOf(entry, conn) {
    return conn.find(m => matches(entry, m)) ?? null;
}

function add(list, mon) {
    return list.length >= MAX_MONITORS || list.some(e => matches(e, mon)) ? list : list.concat([{ desc: mon.desc, default: DEFAULT, names: [], namesBefore: [], keep: [], persistent: false }]);
}

function remove(list, mon) {
    return list.filter(e => !matches(e, mon));
}

function removeAt(list, i) {
    return list.filter((_, k) => k !== i);
}

function update(list, i, patch) {
    return list.map((e, k) => k === i ? Object.assign({}, e, patch) : e);
}

// indices: the new order as indices into list.
function reorder(list, indices) {
    return indices.map(i => list[i]);
}

function isName(n) {
    if (n.length < 1 || n.length > 32 || n[0] === " ")
        return false;
    for (const c of n)
        if (!(c.toLowerCase() !== c.toUpperCase() || /[0-9_ .+-]/.test(c)))
            return false;
    return true;
}

// Names the generator would drop: repeated on any monitor (Quickshell matches windows to
// workspaces by name), not allowed, or beyond the edge of the block; and kept names that are not
// among the monitor's names. Same order as apply.py: names, then namesBefore from the default
// downward. [{ index, name, why }]
function problems(list) {
    const out = [], seen = new Set();
    list.forEach((e, index) => {
        const check = (n, fits) => {
            const why = !isName(n) ? "is not a usable name (letters, digits, space and . + - _; up to 32)" : seen.has(n) ? "is used on another monitor or twice" : !fits ? "does not fit in the block" : "";
            if (why)
                out.push({ index, name: n, why });
            else
                seen.add(n);
            return !why;
        };
        let used = 0;
        for (const n of e.names)
            used += check(n, e.default + used <= BLOCK) ? 1 : 0;
        const before = [];
        for (const n of (e.namesBefore ?? []).slice().reverse())
            if (check(n, e.default - before.length > 1))
                before.push(n);
        for (const n of e.keep ?? [])
            if (!e.names.includes(n) && !(e.namesBefore ?? []).includes(n))
                out.push({ index, name: n, why: "is not one of this monitor's names" });
    });
    return out;
}

function firstId(i) {
    return i * STRIDE + 1;
}

// "Workspaces 101–150, default 121"
function range(i, e) {
    return `Workspaces ${firstId(i)}–${firstId(i) + BLOCK - 1}, default ${defaultId(i, e)}`;
}

// The model in a stored description, for a monitor not connected now: Hyprland describes a
// monitor as "<make> <model> <serial>", so the serial (the last word, capitals and digits) and the
// make (up to its company word, or else its first word) go: "Zenit Communications Inc ZEN PZ270Q
// EXMPLE000002" -> "ZEN PZ270Q". A description it can't split stays whole.
var COMPANY = /^(inc\.?|ltd\.?|limited|corp\.?|corporation|co\.?|company|gmbh|ag|llc|s\.?a\.?)$/i;
function modelOf(desc) {
    let words = String(desc ?? "").trim().split(/\s+/).filter(w => w !== "");
    if (words.length >= 3 && /^[A-Z0-9#-]{6,}$/.test(words[words.length - 1]) && /[0-9]/.test(words[words.length - 1]))
        words = words.slice(0, -1);
    let cut = -1;
    words.forEach((w, i) => {
        if (i < words.length - 1 && COMPANY.test(w))
            cut = i;
    });
    const model = cut >= 0 ? words.slice(cut + 1) : words.length > 1 ? words.slice(1) : words;
    return model.join(" ") || String(desc ?? "");
}

// What a block is called: the connected monitor's model, else the model in its description.
function title(e, conn) {
    const m = monitorOf(e, conn);
    return m ? m.label : modelOf(e.desc);
}

// The workspace id of a block's default, and back: the Default field shows the real id.
function defaultId(i, e) {
    return firstId(i) + e.default - 1;
}
function positionOf(i, id) {
    return id - firstId(i) + 1;
}

// What Super+A / S / D do with the listed monitors (names as the rows show them).
function swapPairs(list, conn) {
    const n = i => title(list[i], conn);
    return [["A", 0, 1], ["S", 0, 2], ["D", 1, 2]].filter(k => list.length > k[2]).map(k => ({ key: k[0], text: `${n(k[1])} ↔ ${n(k[2])}` }));
}
