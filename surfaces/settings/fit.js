.pragma library

// Drift Settings' window size on the monitor it opens on: the size the user last gave
// it on a monitor of that size, else 1500 × 1100, and never more than fits. Hyprland centres the
// window (hypr/drift/rules.lua: center) in the monitor's work area: the screen less what layers
// reserve (the bar) and gaps_out on each side. A window taller than that sticks out at both ends,
// its top under the bar (1280 × 800 with the bar: 721 px).
// `monitor` is one of hyprctl's monitors (width and height in pixels, scale, transform, reserved
// as [left, top, right, bottom] in layout pixels); `gap` is gaps_out; `sizes` is what `keep` made:
// { "2560x1440": { width, height } }, by the monitor's size in layout pixels.

var WANT = { width: 1500, height: 1100 };
var LEAST = { width: 720, height: 480 };

// The monitor's size in layout pixels: scaled, and turned for a 90° or 270° transform.
function logical(m) {
    const s = Number(m.scale) > 0 ? Number(m.scale) : 1;
    const w = m.width / s, h = m.height / s;
    return Number(m.transform) % 2 === 1 ? { w: h, h: w } : { w: w, h: h };
}

function known(monitor) {
    return !!monitor && monitor.width > 0 && monitor.height > 0;
}

// The name a monitor's size is kept under; "" when it cannot be read.
function key(monitor) {
    if (!known(monitor))
        return "";
    const l = logical(monitor);
    return Math.round(l.w) + "x" + Math.round(l.h);
}

function size(monitor, gap, sizes) {
    if (!known(monitor))
        return { width: WANT.width, height: WANT.height };
    const g = Number(gap) >= 0 ? Number(gap) : 0;
    const l = logical(monitor);
    const r = Array.isArray(monitor.reserved) && monitor.reserved.length === 4 ? monitor.reserved.map(v => Number(v) || 0) : [0, 0, 0, 0];
    const own = (sizes || {})[key(monitor)] || {};
    const want = side => Number(own[side]) > 0 ? Math.max(LEAST[side], Math.round(own[side])) : WANT[side];
    return {
        width: Math.min(want("width"), Math.floor(l.w - r[0] - r[2] - 2 * g)),
        height: Math.min(want("height"), Math.floor(l.h - r[1] - r[3] - 2 * g))
    };
}

// The kept sizes from their file's text; {} for none or a broken one.
function read(text) {
    try {
        const v = JSON.parse(text);
        return v && typeof v === "object" && !Array.isArray(v) ? v : {};
    } catch (e) {
        return {};
    }
}

// `sizes` with the window's size kept for `monitor`.
function keep(sizes, monitor, width, height) {
    const k = key(monitor);
    return k === "" ? sizes : Object.assign({}, sizes, { [k]: { width: Math.round(width), height: Math.round(height) } });
}

// The focused monitor from hyprctl's list: the one a new window opens on.
function focused(monitors) {
    return (monitors || []).find(m => m && m.focused) || null;
}

// Where the settings window is, from hyprctl's clients and monitors: { monitor, sized } with
// `sized` false while its size is not the user's (tiled, maximised, fullscreen). null: not found.
function place(clients, monitors) {
    const c = (clients || []).find(x => x && x.class === "drift-settings" && x.mapped !== false);
    const m = c ? (monitors || []).find(x => x && x.id === c.monitor) : null;
    return m ? { monitor: m, sized: c.floating === true && !c.fullscreen } : null;
}
