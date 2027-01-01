.pragma library

// drift · Notifications: where the popups sit and how long they stay. Pure logic, unit tested in
// tests/unit/notifpopups.test.mjs.

// "Position": the presets the popups can take. Top right under the bar (the default, where the
// bar's popouts open too), top centre under the clock, bottom right in the corner, or a stack in
// the lower middle (NotifDeck), above the dock, the OSD and the line you type in. Not the left
// side (workspaces and the window title sit there, and reading starts there).
var POSITIONS = ["topRight", "top", "bottomRight", "bottom"];

// How the popups' window sits for a position: which screen edges it is anchored to, whether the
// newest popup is the one at the bottom (it is always the one nearest the edge), where a popup
// comes in from ("right" or "top"), and "Distance from the edge" (`offset`): px on top of the
// preset, further below the bar at the top, further above the screen's bottom edge at the bottom;
// 0 to 400, anything else is 0.
function place(position, offset) {
    const p = POSITIONS.includes(position) ? position : "topRight";
    const o = Number(offset);
    return {
        position: p,
        top: p === "topRight" || p === "top",
        bottom: p === "bottomRight" || p === "bottom",
        right: p === "topRight" || p === "bottomRight",
        newestAtBottom: p === "bottomRight",
        deck: p === "bottom",
        from: p === "top" ? "top" : p === "bottom" ? "bottom" : "right",
        offset: o > 0 ? Math.min(400, Math.round(o)) : 0
    };
}

// ---- the stack at "Bottom centre" (NotifDeck, Flight) ----

// Its bottom edge above the screen's, as a share of the height: clear of an app's input line and of
// the OSD at the bottom, and of a toast a game's add-on shows there. A dock that shows and is taller pushes it up.
var DECK_RAISE = 0.19;
function deckRaise(height, offset, dockRoom) {
    const o = Number(offset);
    return Math.max(Math.round(height * DECK_RAISE), dockRoom + 24) + (o > 0 ? Math.min(400, Math.round(o)) : 0);
}
// How many edges show behind the front card, and how much narrower each one is.
var BEHIND = 2;
var NARROWER = 0.06;
// A popup that comes forward, or was held, has at least this long to be read.
var READ_MS = 3000;
// On its way to another monitor each card behind follows this share of the way later.
var LAG = 0.03;
// The names of the monitors a straight way from `a` to `b` leads over.
function onWay(screens, a, b) {
    const names = [];
    for (let i = 0; i <= 40; i++) {
        const x = a.x + (b.x - a.x) * i / 40;
        const y = a.y + (b.y - a.y) * i / 40;
        const s = screens.find(m => x >= m.x && x < m.x + m.width && y >= m.y && y < m.y + m.height);
        if (s && !names.includes(s.name))
            names.push(s.name);
    }
    return names;
}

// Seconds a low priority popup stays: about two thirds of "Stay for", at least 3 s, never longer
// than a normal one; 0 (until closed) when normal ones stay until closed.
function lowTimeout(normal) {
    const n = Number(normal) || 0;
    if (n <= 0)
        return 0;
    return Math.min(n, Math.max(3, Math.round(n * 0.625)));
}

// The share of its time a popup has left, 0..1. A popup without a timeout has none (-1): it draws
// no bar.
function fraction(leftMs, timeoutMs) {
    if (!(timeoutMs > 0))
        return -1;
    return Math.max(0, Math.min(1, leftMs / timeoutMs));
}

// With "Reduce motion" the bar does not slide: it drops in steps of this many ms.
var STEP_MS = 1000;

// The share shown with "Reduce motion": rounded up to the next whole step, so it never shows less
// time than is left.
function stepped(leftMs, timeoutMs) {
    const f = fraction(leftMs, timeoutMs);
    if (f < 0)
        return f;
    return fraction(Math.ceil(Math.max(0, leftMs) / STEP_MS) * STEP_MS, timeoutMs);
}

// "Time left as": across the whole card calm water (the default), a soft light or a plain tint, all
// draining to the left; the thin bar on its bottom edge; or nothing. Anything else is the default.
var TIME_LEFT = ["water", "light", "tint", "bar", "off"];

function timeLeftStyle(value) {
    return TIME_LEFT.includes(value) ? value : "water";
}
