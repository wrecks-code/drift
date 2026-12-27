.pragma library
// Hyprland state from its request socket, for HyprQuery and the parts' unit-tested logic.
// Ids (monitor, workspace) come only from this JSON, never from Quickshell's HyprlandWorkspace
// or HyprlandMonitor objects, which can be wrong for good in a process:
// Quickshell 0.3.2 makes its monitor and workspace objects in one first read, sent once
// Hyprland has answered `j/status`. A `Hyprland.refreshMonitors()` or `refreshWorkspaces()`
// from QML before that (the dock did it in Component.onCompleted) is a read that may not make
// objects, and while it runs Quickshell skips its own first read. Then no monitor and no empty
// workspace ever exists, and a workspace with windows is made by name from `j/clients` with no
// address, so its `id` (the address as a number) is -1 until a
// later refreshWorkspaces(). That is what a laptop showed (ids -1, names right); it
// does not depend on renamed workspaces. Names are right either way: match Quickshell's objects
// by name, take ids from here. Quickshell's toplevels carry
// Hyprland's JSON (`lastIpcObject`) only as of their last refresh.

// The request socket: one connection per request, Hyprland answers and closes it.
function socketPath(runtimeDir, signature) {
    return `${runtimeDir}/hypr/${signature}/.socket.sock`;
}

// What to write for `what` (["monitors", "clients"]): `j/monitors`, or a batch of several.
function request(what) {
    const cmds = what.map(w => `j/${w}`);
    return cmds.length === 1 ? cmds[0] : "[[BATCH]]" + cmds.join(";");
}

// Every request of `lists` once, in the order first asked (several queries in one batch).
function union(lists) {
    const out = [];
    for (const l of lists)
        for (const w of l ?? [])
            if (!out.includes(w))
                out.push(w);
    return out;
}

// { <request>: parsed JSON, raw: { <request>: text } } from Hyprland's answer to request(what),
// or null while it is not complete (it can come in pieces) or when it is not JSON ("unknown
// request"). A batch answers each request in turn, separated by blank lines; JSON escapes the
// newlines in strings, so a blank line never stands inside one.
function parse(what, text) {
    const t = String(text ?? "");
    const parts = what.length === 1 ? [t.trim()] : t.split(/\n{3,}/).map(x => x.trim()).filter(x => x !== "");
    if (parts.length !== what.length)
        return null;
    const r = { raw: {} };
    try {
        what.forEach((w, i) => {
            r[w] = JSON.parse(parts[i]);
            r.raw[w] = parts[i];
        });
    } catch (e) {
        return null;
    }
    return r;
}

// The part of a batch's answer `r` one query asked for (`what`), in the same shape.
function pick(r, what) {
    const out = { raw: {} };
    for (const w of what) {
        out[w] = r[w];
        out.raw[w] = r.raw[w];
    }
    return out;
}

// The name of Hyprland's focused monitor in `monitors` (HyprQuery's monitors), or null.
function focusedName(monitors) {
    return (monitors ?? []).find(m => m.focused)?.name ?? null;
}

// The focused monitor's connector name, the one rule: Quickshell's (`Hyprland.focusedMonitor
// ?.name`, it follows focusedmon events) when it has one, else the one Hyprland's list marks, else "".
function focused(quickshellName, monitors) {
    return quickshellName || focusedName(monitors) || "";
}

// The name of the monitor under the pointer, from { cursorpos, monitors } (HyprQuery with
// what: ["cursorpos", "monitors"]), or null. Hyprland's focused monitor can be another one
// (the pointer over a window on the left screen, the focus still on the right).
function monitorAt(r) {
    const c = r?.cursorpos;
    if (!c)
        return null;
    for (const m of r?.monitors ?? []) {
        const s = monitorSize(m);
        if (c.x >= m.x && c.x < m.x + s.w && c.y >= m.y && c.y < m.y + s.h)
            return m.name;
    }
    return null;
}

// A monitor's size in the layout's pixels: Hyprland reports it in the output's own, before
// rotation and scale.
function monitorSize(m) {
    const rot = m.transform % 2 === 1;
    return { w: (rot ? m.height : m.width) / m.scale, h: (rot ? m.width : m.height) / m.scale };
}

// Whether window `c` (its JSON) reaches into the rectangle x, y, w, h (the layout's pixels): "a
// window covers it" for the dock and the bar. A hidden window, or one without geometry,
// covers nothing.
function overlaps(c, x, y, w, h) {
    if (!c || !c.at || !c.size || c.hidden)
        return false;
    return c.at[0] < x + w && c.at[0] + c.size[0] > x && c.at[1] < y + h && c.at[1] + c.size[1] > y;
}

// Whether a floating window stands on one of the workspaces `wsIds`. Hyprland raises no event
// while one is dragged or resized, so a part that judges by window geometry polls only while this
// holds; tiled windows change with an event.
function floatingOn(clients, wsIds) {
    return (clients ?? []).some(c => c && !c.hidden && c.floating && wsIds.includes(c.workspace?.id ?? -1));
}

// Windows a user can see and pick: mapped, not hidden, on a real workspace, and not tagged
// `drift-skip` by a window rule in custom.lua (a game's overlay: Hyprland never focuses it,
// so as a dock entry or switcher pick it did nothing). Rule-set tags read "drift-skip*".
function isRealWindow(c) {
    return c.mapped !== false && c.hidden !== true && (c.workspace?.id ?? 0) > 0 && !(c.tags ?? []).some(t => t.replace(/\*$/, "") === "drift-skip");
}

// The monitors whose shown workspace has a fullscreen window (mode 2 or 3; 1 is maximized), by
// name: a Top layer that maps there would stand over the app. A special workspace shown
// on a monitor counts as well.
function fullscreenMonitors(monitors, clients) {
    return (monitors ?? []).filter(m => (clients ?? []).some(c => (c.fullscreen ?? 0) >= 2 && c.mapped !== false && shownWorkspaces(m).includes(c.workspace?.id))).map(m => m.name);
}

// The workspaces a monitor shows: its active one and a special workspace opened over it.
function shownWorkspaces(m) {
    return [m.activeWorkspace?.id, m.specialWorkspace?.id].filter(id => id !== undefined && id !== 0);
}

// The monitors (by name) where a window on a shown workspace reaches into the top `strip` pixels:
// the bar's "Smart" hiding. Judged as if nothing reserved room at the top, so that the bar
// taking its strip or giving it back changes nothing here: a tiled or maximised window stands below
// the reserved room ("Make room") and moves up into the strip once it is given back; judged where
// it stands, the bar would hide, give the strip back, see the window grow into it, and so on. Such
// a window counts from the top of the room the windows have (Hyprland's `reserved`); a floating
// one, which Hyprland leaves where it is, by where it stands.
function coveredMonitors(monitors, clients, strip) {
    return (monitors ?? []).filter(m => {
        const ws = shownWorkspaces(m);
        const top = m.reserved?.[1] ?? 0;
        const w = monitorSize(m).w;
        return (clients ?? []).some(c => {
            if (!c || c.mapped === false || !ws.includes(c.workspace?.id ?? -1))
                return false;
            const lift = c.floating && !((c.fullscreen ?? 0) >= 1) ? 0 : top;
            return overlaps(c, m.x, m.y + lift, w, strip);
        });
    }).map(m => m.name);
}
