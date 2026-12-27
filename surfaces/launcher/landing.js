.pragma library
.import "kit/qs/hypr.js" as Hypr

// Landing (drift · Landing): the decisions behind the launcher on an empty workspace, kept free of
// QML so tests/unit/landing.test.mjs can run them on recorded hyprctl output. Launcher.qml feeds
// them HyprQuery's monitors and clients and acts on the answers.

// HyprQuery's answer for ["monitors", "clients"]. Only windows on real workspaces count (the
// tray container on special:tray and unmapped/hidden ones would keep a workspace "not empty").
// null when there is no readable answer.
function readState(r) {
    const mons = r?.monitors;
    const clients = r?.clients;
    if (!Array.isArray(mons) || !Array.isArray(clients))
        return null;
    // Ids of workspaces that stay when empty (bases): only when the query asked for workspaces.
    const ws = r.workspaces;
    return {
        mons: mons,
        clients: clients.filter(Hypr.isRealWindow),
        persistent: Array.isArray(ws) ? ws.filter(w => w.ispersistent).map(w => w.id) : null
    };
}

// Does monitor m show a workspace without windows? A special workspace on top never counts.
function isEmptyOn(st, m) {
    const id = m.activeWorkspace?.id ?? 0;
    if (id <= 0 || (m.specialWorkspace?.id ?? 0) !== 0)
        return false;
    return !st.clients.some(c => c.workspace.id === id);
}

// Monitor name -> { ws: shown workspace id, empty, stays: the workspace survives being empty
// (persistent base; true when not known) }.
function snapshot(st) {
    const out = {};
    for (const m of st.mons) {
        const ws = m.activeWorkspace?.id ?? 0;
        out[m.name] = {
            ws: ws,
            empty: isEmptyOn(st, m),
            stays: !st.persistent || st.persistent.includes(ws)
        };
    }
    return out;
}

// Which monitor gets Landing, comparing the last snapshot with now; null for none.
//   cause:  what last took a window away ("move", "close" or "")
//   closed: a window closed in the last moments
//   afterClose: drift · Landing "Also after closing the last window"
// 1. A screen switched to an empty workspace. Which screen changed decides, not which one has
//    focus: the pointer can hand focus to another screen within the dwell.
// 2. A screen kept its workspace but lost the last window on it: dragged or moved away (a
//    window pulled to the middle and dragged back), or closed (setting). Closed
//    only on a workspace that stays: drift · Workspaces' backToDefault leaves one for the default 300 ms later,
//    and Landing flashed up before that switch; rule 1 then decides on the base.
function trigger(prev, now, mons, cause, closed, afterClose) {
    if (!prev)
        return null;
    if (!closed || afterClose) {
        const m = mons.find(x => now[x.name]?.empty && prev[x.name] && prev[x.name].ws !== now[x.name].ws);
        if (m)
            return m;
    }
    return mons.find(x => {
        const a = prev[x.name], b = now[x.name];
        return b?.empty && a && a.ws === b.ws && !a.empty && (cause === "move" || (cause === "close" && afterClose && b.stays));
    }) ?? null;
}

// Monitor name -> workspace ids it showed, the latest first (at most 20). Hyprland only says what
// a monitor shows now, so the watcher keeps this from its snapshots for refill().
function remember(recent, now) {
    const out = {};
    for (const name in now) {
        const ws = now[name].ws;
        const seen = (recent?.[name] ?? []).filter(id => id !== ws);
        out[name] = (ws > 0 ? [ws].concat(seen) : seen).slice(0, 20);
    }
    return out;
}

// Where monitor m goes when moving its last window away emptied the workspace it shows:
// the workspace it showed last that still has windows, else the nearest one with windows above
// the emptied one, else the nearest below. 0 when the monitor has no other workspace with windows.
function refill(st, m, recent) {
    const shown = m.activeWorkspace?.id ?? 0;
    const busy = [];
    for (const c of st.clients) {
        const id = c.workspace.id;
        if (c.monitor === m.id && id > 0 && id !== shown && !busy.includes(id))
            busy.push(id);
    }
    for (const id of recent?.[m.name] ?? [])
        if (busy.includes(id))
            return id;
    busy.sort((a, b) => a - b);
    return busy.find(id => id > shown) ?? busy[busy.length - 1] ?? 0;
}

// What the watcher does, comparing the last snapshot with now: null for nothing, else { mon, ws }:
// ws 0 = Landing on mon, ws > 0 = switch mon to that workspace. trigger() picks the monitor; one
// that kept its workspace but lost the last window by a move goes to refill()'s workspace instead
// of Landing while toLast (drift · Landing "Go back to the screen's other windows").
function decide(prev, now, st, cause, closed, afterClose, toLast, recent) {
    const m = trigger(prev, now, st.mons, cause, closed, afterClose);
    if (!m)
        return null;
    const moved = cause === "move" && prev[m.name].ws === now[m.name].ws;
    return {
        mon: m,
        ws: toLast && moved ? refill(st, m, recent) : 0
    };
}

// The Lua the watcher dispatches to switch monitor `name` to workspace `ws` and hand the focus back
// to monitor `back` (Hyprland shows a workspace by focusing it, which takes its monitor along).
// One expression, so both run in order.
function switchCommand(name, ws, back) {
    const show = `hl.dsp.focus({ workspace = "${ws}" })`;
    if (!back || back === name)
        return show;
    return `(function() hl.dispatch(${show}); return hl.dsp.focus({ monitor = "${back}" }) end)()`;
}

// The window a Hyprland event puts on Landing's workspace (`ws` its id, `name` its name), as its
// address with 0x; "" for none. openwindow carries the workspace's name (address,name,class,title),
// movewindowv2 its id (address,id,name): on renamed workspaces ("mail" for 221) the name is not the
// id, and comparing the id alone left Landing up over a window that had just opened.
function arrival(event, data, ws, name) {
    const f = String(data ?? "").split(",");
    const at = event === "openwindow" ? f[1] === (name || String(ws)) : event === "movewindowv2" ? f[1] === String(ws) : false;
    if (!at || !f[0])
        return "";
    return f[0].startsWith("0x") ? f[0] : "0x" + f[0];
}

// ---- The pointer entering a screen ----------------------------------------------------

// Layer namespaces of the panels that take over a screen or the keyboard (overview, switcher,
// power menu, clipboard, polkit, bar popouts and prompts): while one is open on any screen, the
// pointer brings up nothing. They are mapped only while open.
var OVERLAYS = ["drift-overview", "drift-switcher", "drift-power", "drift-clipboard", "drift-polkit", "drift-bar-popout", "drift-bar-wifi", "drift-bar-bluetooth"];

// Is one of OVERLAYS open? layers: HyprQuery's "layers" ({ <monitor>: { levels: { <n>: [...] } } }).
function overlayOpen(layers) {
    for (const mon in layers ?? {}) {
        const levels = layers[mon]?.levels ?? {};
        for (const n in levels)
            if ((levels[n] ?? []).some(s => OVERLAYS.includes(s.namespace)))
                return true;
    }
    return false;
}

// Is a window being dragged across monitor m? The pointer is over a window on a workspace another
// screen shows (a dragged window stays on its own workspace until it is dropped). Windows on
// hidden workspaces keep their old position and never count.
function dragging(st, m, cursor) {
    const own = m.activeWorkspace?.id ?? 0;
    const shown = st.mons.filter(x => x.name !== m.name).map(x => x.activeWorkspace?.id ?? 0);
    return st.clients.some(c => {
        const id = c.workspace.id;
        if (id === own || !shown.includes(id) || !c.at || !c.size)
            return false;
        return cursor.x >= c.at[0] && cursor.x < c.at[0] + c.size[0] && cursor.y >= c.at[1] && cursor.y < c.at[1] + c.size[1];
    });
}

// Which monitor the pointer, having entered monitor `name` and stayed for the dwell, brings Landing
// up on; null for none.
//   cursor: hyprctl's cursorpos; layers: hyprctl's layers
//   ctx.on:        "Show on an empty workspace" and "Show when the pointer enters" both on
//   ctx.busy:      the launcher is open for something else (search), or just jumped itself
//   ctx.landingOn: the monitor Landing is up on now ("" for none)
//   ctx.dismissed: the monitor Landing was closed on (Escape) while the pointer has not left it since
// Only while the pointer is still on that monitor, its workspace is empty, no overlay is open and
// no window is being dragged across.
function pointerEnter(st, name, cursor, layers, ctx) {
    if (!ctx.on || ctx.busy || !st || !cursor)
        return null;
    const m = st.mons.find(x => x.name === name);
    if (!m || name === ctx.landingOn || name === ctx.dismissed)
        return null;
    if (Hypr.monitorAt({ cursorpos: cursor, monitors: st.mons }) !== name)
        return null;
    if (!isEmptyOn(st, m) || overlayOpen(layers) || dragging(st, m, cursor))
        return null;
    return m;
}

// The pointer entered monitor `entered`: does the Landing up on `landingOn` close? Only one the
// pointer brought up (byPointer), on another monitor, and only while nothing was typed in it.
function pointerLeaveCloses(landingOn, byPointer, typed, entered) {
    return byPointer && landingOn !== "" && entered !== landingOn && !typed;
}

// The monitor a close of Landing on `closedOn` dismisses: only the one the pointer is on (a
// Landing closed elsewhere, say by a script or a Super tap, must not block a later enter there).
function dismissedBy(closedOn, pointerOn) {
    return closedOn !== "" && closedOn === pointerOn ? closedOn : "";
}

// The monitor still dismissed once Hyprland's state is `now` (snapshot()): a window on it since ends
// the dismissal. Landing then comes back by the pointer when that screen is empty again.
function dismissedNow(dismissed, now) {
    return dismissed !== "" && now?.[dismissed] && !now[dismissed].empty ? "" : dismissed;
}

// The monitor still dismissed after the pointer entered `entered`: leaving it ends the dismissal.
function stillDismissed(dismissed, entered) {
    return entered === dismissed ? dismissed : "";
}

// The windows of the other screens for the cards at the left and right edge of monitor m.
//   which: "off" | "visible" (on a shown workspace) | "all"
//   order: "workspace" (nearest screen, then workspace id like the stack you scroll through, 9
//          above 10, then top-left first; wsBreak marks the first window of the next workspace)
//          | "recent" (nearest screen, then last used first)
//   count: at most this many per screen
// Each window also gets: col (0 = nearest other screen on that side, 1 = the one beyond: the view
// puts each screen in its own column, nearest towards the middle) and onShown (its workspace is
// the one its screen shows now; the view keeps that live through shownWs()).
function sides(st, m, which, order, count) {
    const left = [], right = [];
    if (which !== "off") {
        const cx = m.x + m.width / m.scale / 2;
        const shownWs = st.mons.map(x => x.activeWorkspace?.id);
        for (const c of st.clients) {
            const cm = st.mons.find(x => x.id === c.monitor);
            if (!cm || cm.name === m.name)
                continue;
            if (which === "visible" && !shownWs.includes(c.workspace.id))
                continue;
            const mx = cm.x + cm.width / cm.scale / 2;
            c.dist = Math.abs(mx - cx);
            c.onShown = c.workspace.id === (cm.activeWorkspace?.id ?? 0);
            (mx < cx ? left : right).push(c);
        }
    }
    const byWs = (a, b) => a.dist - b.dist || a.workspace.id - b.workspace.id || (a.at?.[1] ?? 0) - (b.at?.[1] ?? 0) || (a.at?.[0] ?? 0) - (b.at?.[0] ?? 0);
    const byRecent = (a, b) => a.dist - b.dist || (a.focusHistoryID ?? 0) - (b.focusHistoryID ?? 0);
    const pick = l => {
        const out = [];
        let col = -1, n = 0, dist = -1;
        for (const c of l.sort(order === "recent" ? byRecent : byWs)) {
            const first = c.dist !== dist;
            dist = c.dist;
            if (first) {
                col++;
                n = 0;
            }
            if (n >= count)
                continue;
            n++;
            c.col = col;
            c.wsBreak = order !== "recent" && !first && c.workspace.id !== out[out.length - 1].workspace.id;
            out.push(c);
        }
        return out;
    };
    return {
        left: pick(left),
        right: pick(right)
    };
}

// A still that is black all over (a window never drawn since it opened: an app started silently on
// a hidden workspace at login): RGBA bytes of a small sample from SideCard's probe. Empty = not
// known, so not blank.
// Monitor id -> workspace id it shows, for the cards' "on screen now" frame.
function shownWs(st) {
    const out = {};
    for (const m of st.mons)
        out[m.id] = m.activeWorkspace?.id ?? 0;
    return out;
}

function isBlank(rgba) {
    if (!rgba || rgba.length < 4)
        return false;
    let max = 0;
    for (let i = 0; i + 2 < rgba.length; i += 4)
        max = Math.max(max, rgba[i], rgba[i + 1], rgba[i + 2]);
    return max < 10;
}
