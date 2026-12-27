.pragma library
.import "kit/qs/hypr.js" as Hypr

// drift · Desktop: whether a right click hit the empty desktop, kept free of QML so
// tests/unit/desktop.test.mjs can run it on recorded hyprctl output. Desktop.qml feeds it
// HyprQuery's ["cursorpos", "monitors", "clients", "layers"] and opens the menu where it says.

// Layers that are not in the way: the wallpaper (Background), the menu's own window, and Landing
// (the launcher on the Top layer, which covers every empty workspace; as the search it is on
// Overlay and is in the way).
function seeThrough(namespace, level) {
    return level === "0" || namespace === "drift-desktop" || (namespace === "drift-launcher" && level === "2");
}

// { monitor, x, y } (x, y on that monitor, in the layout's pixels) when nothing but the wallpaper
// is under the pointer: no window on a workspace the monitor shows, no fullscreen window there at
// all, no layer (bar, dock, a popup, the overview) but those above; else null.
function emptyAt(r) {
    const c = r?.cursorpos;
    const name = Hypr.monitorAt(r);
    const m = (r?.monitors ?? []).find(x => x.name === name);
    if (!c || !m)
        return null;
    const ws = Hypr.shownWorkspaces(m);
    for (const w of r.clients ?? []) {
        if (w.mapped === false || !(ws.includes(w.workspace?.id) || (w.pinned && w.monitor === m.id)))
            continue;
        if ((w.fullscreen ?? 0) >= 2 || Hypr.overlaps(w, c.x, c.y, 1, 1))
            return null;
    }
    const levels = r.layers?.[name]?.levels ?? {};
    for (const level of Object.keys(levels))
        for (const l of levels[level] ?? [])
            if (!seeThrough(l.namespace, level) && c.x >= l.x && c.x < l.x + l.w && c.y >= l.y && c.y < l.y + l.h)
                return null;
    return { monitor: name, x: c.x - m.x, y: c.y - m.y };
}

// Where the menu's panel goes for a click at x, y on a screen sw × sh: its corner at the pointer,
// to the left or above it where it would run past the edge (`gap` from it), and the corner it
// grows from.
function place(x, y, w, h, sw, sh, gap) {
    const left = x + w > sw - gap;
    const up = y + h > sh - gap;
    return {
        x: Math.max(gap, left ? x - w : x),
        y: Math.max(gap, up ? y - h : y),
        origin: (up ? "bottom" : "top") + (left ? "Right" : "Left")
    };
}
