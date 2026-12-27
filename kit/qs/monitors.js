.pragma library

// "Show on": the monitors a surface uses. One setting for everything that sits on a monitor; its
// row is kit/DriftMonitors.qml, the rule is in docs/STANDARDS.md (Settings). The stored value:
//   "focused"        the focused monitor
//   "all"            every connected monitor
//   ["<desc>", ...]  these monitors, by Hyprland's description (make, model and serial, as
//                    `hyprctl monitors` shows it, without the " (DP-6)" it may end with): the same
//                    names as driftWorkspaces.monitors, so a dock that renames DP-6 to DP-10
//                    changes nothing. Two monitors with the same description (no serial) are
//                    "<desc>" and "<desc> #2", left to right. An older value that is only a model
//                    ("ZEN PZ270Q") or the start of a description still matches.
// A monitor here is one of Hyprland's (HyprQuery { what: ["monitors"] }): { name (the connector),
// description, model, x, y, disabled }. Quickshell's screens have no serial number, so two
// monitors of one model can only be told apart through Hyprland.

var MODES = ["focused", "all", "these"];

// "focused", "all" or "these".
function mode(value) {
    return Array.isArray(value) ? "these" : value === "all" ? "all" : "focused";
}

// The stored list without empty or repeated entries ("desc:" as Hyprland's rules write it is dropped).
function picked(value) {
    const out = [];
    for (const e of Array.isArray(value) ? value : []) {
        if (typeof e !== "string")
            continue;
        const s = (e.startsWith("desc:") ? e.slice(5) : e).trim();
        if (s !== "" && !out.includes(s))
            out.push(s);
    }
    return out;
}

// The description a monitor goes by: hyprctl's, without the " (DP-1)" it may end with.
function descOf(mon) {
    const d = String(mon.description ?? "");
    const tail = ` (${mon.name})`;
    return d.endsWith(tail) ? d.slice(0, -tail.length) : d;
}

// Connected, enabled monitors, left to right: [{ name, key, desc, model, label }]. `key` is what
// the list stores for it; `label` is what a row shows (the model, "#2" on a second identical one).
function connected(monitors) {
    const seen = {};
    return (Array.isArray(monitors) ? monitors : []).filter(m => m && !m.disabled && typeof m.name === "string" && m.name !== "")
        .slice().sort((a, b) => (a.x ?? 0) - (b.x ?? 0) || (a.y ?? 0) - (b.y ?? 0))
        .map(m => {
            const desc = descOf(m) || String(m.model || "") || m.name;
            const n = seen[desc] = (seen[desc] ?? 0) + 1;
            const label = String(m.model || "") || m.name;
            return { name: m.name, key: n === 1 ? desc : `${desc} #${n}`, desc, model: String(m.model ?? ""), label: n === 1 ? label : `${label} #${n}` };
        });
}

// The connected monitors one stored entry means: its own key first, else every monitor whose
// description starts with it, else every monitor of that model.
function resolve(entry, conn) {
    const own = conn.filter(m => m.key === entry);
    if (own.length > 0)
        return own;
    const start = conn.filter(m => m.desc.startsWith(entry) && !/ #\d+$/.test(entry));
    return start.length > 0 ? start : conn.filter(m => m.model !== "" && m.model === entry);
}

// The connector names to show on, left to right. `monitors`: Hyprland's list; `focused`: the
// focused monitor's connector name. A stored monitor that is not connected is skipped; with none
// left, it is the focused monitor (the first connected one if Hyprland named none).
// The screen a surface takes when no other is known yet (before Hyprland's list is in, a "Show on"
// that matches nothing): Quickshell's first. The one place that picks it.
function fallbackScreen(screens) {
    return Array.from(screens ?? [])[0] ?? null;
}

function showOn(value, monitors, focused) {
    const conn = connected(monitors);
    const fallback = focused ? [focused] : conn.length > 0 ? [conn[0].name] : [];
    const m = mode(value);
    if (m === "focused")
        return fallback;
    const names = m === "all" ? conn.map(c => c.name) : conn.filter(c => isPicked(value, conn, c)).map(c => c.name);
    return names.length > 0 ? names : fallback;
}

// ---- for the row ----

// Does the stored entry mean `mon`? Compared by connector name: QML hands a delegate a copy.
function means(entry, conn, mon) {
    return resolve(entry, conn).some(c => c.name === mon.name);
}

// Is `mon` (an entry of connected()) one of the picked monitors?
function isPicked(value, conn, mon) {
    return picked(value).some(e => means(e, conn, mon));
}

// Stored entries that match no connected monitor: kept, shown as not connected.
function missing(value, conn) {
    return picked(value).filter(e => resolve(e, conn).length === 0);
}

// The list after switching `mon` on or off. Switching off drops the entries that meant it; an
// older entry that meant several monitors (a model) is replaced by the keys of the others.
function toggle(value, conn, mon, on) {
    const list = picked(value);
    if (on)
        return isPicked(list, conn, mon) ? list : list.concat([mon.key]);
    const out = [];
    for (const e of list) {
        if (!means(e, conn, mon))
            out.push(e);
        else
            for (const other of resolve(e, conn))
                if (other.name !== mon.name && !out.includes(other.key))
                    out.push(other.key);
    }
    return out;
}

// Drops a stored entry (a monitor that is not connected).
function forget(value, entry) {
    return picked(value).filter(e => e !== entry);
}

// What the "These monitors" list starts with when it is picked: the focused monitor.
function start(conn, focused) {
    const f = conn.find(c => c.name === focused) ?? conn[0];
    return f ? [f.key] : [];
}

// ---- one monitor (DriftMonitors with `single`) ----
// The stored value is "" for the focused monitor or one monitor's description (its start is
// enough, "desc:" in front is dropped), as Hyprland's rules take it.

// The monitors to pick one from, left to right, one per description: [{ desc, label }]. Two of one
// model say where they stand ("ACME U2700QE (left)"), more of them their number from the left.
function singleChoices(conn) {
    const out = [];
    for (const c of conn)
        if (!out.some(o => o.desc === c.desc))
            out.push({ desc: c.desc, label: c.label });
    return out.map(o => {
        const twins = out.filter(x => x.label === o.label);
        const i = twins.indexOf(o);
        return twins.length === 1 ? o : { desc: o.desc, label: `${o.label} (${twins.length === 2 ? ["left", "right"][i] : i + 1 + " from the left"})` };
    });
}

// What the stored value picks among `choices`: { value, missing }. `value` is "" (the focused
// monitor), a choice's desc, or the stored text when no choice matches (`missing`: not connected now).
function singlePick(value, choices) {
    const raw = typeof value === "string" ? value : "";
    const s = (raw.startsWith("desc:") ? raw.slice(5) : raw).trim();
    if (s === "")
        return { value: "", missing: false };
    const c = choices.find(o => o.desc === s) ?? choices.find(o => o.desc.startsWith(s));
    return c ? { value: c.desc, missing: false } : { value: s, missing: true };
}
