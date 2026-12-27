.pragma library

// drift · Keyboard & Mouse: the layout list (kbLayout "de,us(intl)") and the choices the page
// offers, from XKB's own list (rules/evdev.lst) and the installed cursor themes. Pure functions
// (tests/unit/input.test.mjs).

// [{ value: "de" | "de(nodeadkeys)", label: "German" | "German (no dead keys)" }] of evdev.lst.
function parseLayouts(text) {
    const out = [];
    let section = "";
    for (const line of String(text).split("\n")) {
        const head = line.match(/^! (\w+)/);
        if (head) {
            section = head[1];
            continue;
        }
        if (section === "layout") {
            const m = line.match(/^\s+(\S+)\s+(.+?)\s*$/);
            if (m)
                out.push({ value: m[1], label: m[2] });
        } else if (section === "variant") {
            const m = line.match(/^\s+(\S+)\s+(\S+):\s+(.+?)\s*$/);
            if (m)
                out.push({ value: `${m[2]}(${m[1]})`, label: m[3] });
        }
    }
    return out;
}

// What the page shows for a layout: its name, or the XKB name when the list doesn't know it.
function label(all, value) {
    return all.find(l => l.value === value)?.label ?? value;
}

// Up to `max` layouts whose name or XKB name contains every word of `query`, the ones already
// picked left out; plain layouts before their variants, then by name.
function search(all, query, picked, max) {
    const words = String(query).toLowerCase().split(/\s+/).filter(w => w !== "");
    if (words.length === 0)
        return [];
    return all.filter(l => !picked.includes(l.value) && words.every(w => l.label.toLowerCase().includes(w) || l.value.toLowerCase().includes(w)))
        .sort((a, b) => (a.value.includes("(") - b.value.includes("(")) || a.label.localeCompare(b.label))
        .slice(0, max);
}

// The cursor themes, one folder name a line (folders with a cursors/ folder), each once and sorted;
// the one in use stays in the list even when it is not installed.
function cursorThemes(text, current) {
    const names = String(text).split("\n").map(s => s.trim()).filter(s => s !== "" && s !== "default");
    if (current && !names.includes(current))
        names.push(current);
    return [...new Set(names)].sort((a, b) => a.localeCompare(b));
}

// The themes as tiles: one per theme, its mirrored copy ("…-Right", for the left hand)
// behind the same tile. A tile's value is what a click on it stores; the picked one keeps the
// stored name, mirrored or not.
const MIRRORED = "-Right";
function cursorTiles(names, current, leftHanded) {
    return names.filter(n => !(n.endsWith(MIRRORED) && names.includes(n.slice(0, -MIRRORED.length)))).map(n => {
        const mirrored = n + MIRRORED;
        return { value: current === n || current === mirrored ? current : cursorFor(n, names, leftHanded), label: n.replace(/[-_]+/g, " ") };
    });
}
// The copy of `theme` for this hand, the theme itself where there is no other.
function cursorFor(theme, names, leftHanded) {
    const base = theme.endsWith(MIRRORED) ? theme.slice(0, -MIRRORED.length) : theme;
    const want = leftHanded ? base + MIRRORED : base;
    return names.includes(want) ? want : theme;
}
