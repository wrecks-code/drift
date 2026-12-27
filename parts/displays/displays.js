.pragma library

// Hyprland's monitor list (HyprQuery "monitors all") as drift · Displays shows it.

function number(v) {
    return String(Math.round(v * 100) / 100);
}

// On and showing a picture of its own: the monitors that make up the arrangement.
function isActive(m) {
    return !!m && !m.disabled && String(m.mirrorOf ?? "none") === "none";
}

function name(m) {
    return m ? m.model || m.name : "";
}

// Left to right, then top to bottom; mirrored ones and the ones switched off last.
function ordered(monitors) {
    return monitors.slice().sort((a, b) => (!!a.disabled - !!b.disabled) || (!isActive(a) - !isActive(b)) || a.x - b.x || a.y - b.y);
}

// "Left", "Middle", "Right" for a row of monitors side by side, else "" (the position says it).
function place(list, index) {
    const on = list.filter(isActive);
    if (index >= on.length || on.length < 2 || on.length > 3 || on.some(m => m.y !== on[0].y))
        return "";
    return index === 0 ? "Left" : index === on.length - 1 ? "Right" : "Middle";
}

function title(list, index) {
    const m = list[index];
    const where = place(list, index);
    return (where ? where + "  ·  " : "") + name(m);
}

// How a monitor is called among the others: where it stands only when two have one name.
function told(m, list) {
    return list.filter(o => name(o) === name(m)).length > 1 ? title(list, list.indexOf(m)) : name(m);
}

function colour(m) {
    const preset = m.colorManagementPreset || "srgb";
    const names = { srgb: "SDR", edid: "SDR, EDID colours", wide: "Wide colour", hdr: "HDR", hdredid: "HDR, EDID colours", auto: "Automatic colour" };
    const deep = /2101010/.test(m.currentFormat || "") ? ", 10-bit" : "";
    return (names[preset] ?? preset) + deep;
}

const TURNS = { 0: "Normal", 1: "90°", 2: "180°", 3: "270°", 4: "Flipped", 5: "Flipped 90°", 6: "Flipped 180°", 7: "Flipped 270°" };

function summary(m, list) {
    if (m.disabled)
        return "Off";
    if (m.mirror_description) {
        const source = (list || []).find(o => o.id_description === m.mirror_description);
        return "Same picture as " + (source ? name(source) : m.mirror_description);
    }
    const turned = m.transform ? [`turned ${TURNS[m.transform]}`] : [];
    return [`${m.width} × ${m.height}`, `${Math.round(m.refreshRate)} Hz`, `scale ${number(m.scale)}`, ...turned, `at ${m.x}, ${m.y}`, colour(m), `VRR ${m.vrr ? "on" : "off"}`].join("  ·  ");
}

// The size a monitor takes in the arrangement: turned and scaled.
function size(m) {
    const turned = (m.transform || 0) % 2;
    return { w: Math.round((turned ? m.height : m.width) / m.scale), h: Math.round((turned ? m.width : m.height) / m.scale) };
}

// The arrangement as boxes that fit `width` × `height`, centred: the active monitors at their
// places, each with the names of the monitors that show the same picture.
function picture(list, width, height) {
    const on = list.filter(isActive).map(m => Object.assign({ m }, size(m)));
    if (!on.length || width <= 0 || height <= 0)
        return [];
    const x0 = Math.min(...on.map(b => b.m.x)), y0 = Math.min(...on.map(b => b.m.y));
    const x1 = Math.max(...on.map(b => b.m.x + b.w)), y1 = Math.max(...on.map(b => b.m.y + b.h));
    const k = Math.min(width / (x1 - x0), height / (y1 - y0));
    const ox = (width - (x1 - x0) * k) / 2, oy = (height - (y1 - y0) * k) / 2;
    return on.map(b => ({
        description: b.m.id_description,
        label: name(b.m),
        mirrors: list.filter(o => !o.disabled && o.mirror_description === b.m.id_description).map(name),
        x: Math.round(ox + (b.m.x - x0) * k), y: Math.round(oy + (b.m.y - y0) * k),
        width: Math.round(b.w * k), height: Math.round(b.h * k)
    }));
}

const SIDES = [["left-of", "Left"], ["right-of", "Right"], ["above", "Above"], ["below", "Below"]];

// One entry per other active monitor: where `m` can go next to it, and where it is now.
// { description, title, options: [{ label, value, current }] }; a value is what `place` takes.
function sides(m, list) {
    if (!isActive(m))
        return [];
    const a = Object.assign({ x: m.x, y: m.y }, size(m));
    const near = (p, q) => Math.abs(p - q) <= 1;
    return list.filter(o => isActive(o) && o !== m).map(o => {
        const b = Object.assign({ x: o.x, y: o.y }, size(o));
        const across = a.y < b.y + b.h && b.y < a.y + a.h, along = a.x < b.x + b.w && b.x < a.x + a.w;
        const now = across && near(a.x + a.w, b.x) ? "left-of" : across && near(b.x + b.w, a.x) ? "right-of"
            : along && near(a.y + a.h, b.y) ? "above" : along && near(b.y + b.h, a.y) ? "below" : "";
        return { description: o.id_description, title: told(o, list),
            options: SIDES.map(([v, label]) => ({ label, value: `${v}:${o.id_description}`, current: v === now })) };
    });
}

// The monitors that show the same picture as `m`.
function mirroredBy(m, list) {
    return list.filter(o => !o.disabled && m && o.mirror_description === m.id_description);
}

// "Its own picture" or the same as another active monitor; values are what `mirror` takes.
function pictures(m, list) {
    const others = list.filter(o => isActive(o) && o !== m);
    if (!m || m.disabled || !others.length)
        return [];
    return [{ label: "Its own", value: "none", current: !m.mirror_description }].concat(
        others.map(o => ({ label: "Same as " + told(o, list), value: o.id_description, current: m.mirror_description === o.id_description })));
}

// Why `m` cannot be switched off, or "".
function staysOn(m, list) {
    if (mirroredBy(m, list).length)
        return "Another monitor shows its picture.";
    if (isActive(m) && list.filter(isActive).length < 2)
        return "It is the only monitor on.";
    return "";
}

const SCALES = [1, 1.25, 1.333333, 1.5, 1.6, 1.666667, 2];

function modes(m) {
    return (m.availableModes || []).map(s => {
        const p = /^(\d+)x(\d+)@([\d.]+)Hz$/.exec(s);
        return p ? { width: +p[1], height: +p[2], hz: +p[3], value: s.slice(0, -2) } : null;
    }).filter(x => x);
}

function closest(list, hz) {
    return list.slice().sort((a, b) => Math.abs(a.hz - hz) - Math.abs(b.hz - hz))[0];
}

// Resolutions of the monitor's own shape from 1280 wide, plus the one in use; each takes the
// refresh rate nearest to the current one.
function resolutions(m) {
    const all = modes(m);
    const native = all.slice().sort((a, b) => b.width * b.height - a.width * a.height)[0];
    const sizes = [];
    for (const x of all) {
        const current = x.width === m.width && x.height === m.height;
        const usual = x.width >= 1280 && Math.abs(x.width / x.height - native.width / native.height) < 0.02;
        if ((current || usual) && !sizes.some(s => s.width === x.width && s.height === x.height))
            sizes.push(x);
    }
    return sizes.sort((a, b) => b.width - a.width || b.height - a.height).map(s => ({
        label: `${s.width} × ${s.height}`,
        value: closest(all.filter(x => x.width === s.width && x.height === s.height), m.refreshRate).value,
        current: s.width === m.width && s.height === m.height
    }));
}

function rates(m) {
    const here = modes(m).filter(x => x.width === m.width && x.height === m.height);
    const current = here.length ? closest(here, m.refreshRate) : null;
    const byLabel = {};
    for (const x of here) {
        const label = Math.round(x.hz);
        if (!byLabel[label] || x === current || (byLabel[label] !== current && Math.abs(x.hz - label) < Math.abs(byLabel[label].hz - label)))
            byLabel[label] = x;
    }
    return Object.keys(byLabel).map(Number).sort((a, b) => a - b).map(label => ({ label: `${label} Hz`, value: byLabel[label].value, current: byLabel[label] === current }));
}

function scales(m) {
    const fits = s => [m.width, m.height].every(v => Math.abs(v / s - Math.round(v / s)) < 0.01);
    const list = SCALES.filter(fits);
    if (!list.some(s => Math.abs(s - m.scale) < 0.005))
        list.push(m.scale);
    return list.sort((a, b) => a - b).map(s => ({ label: number(s), value: String(s), current: Math.abs(s - m.scale) < 0.005 }));
}

function choice(options, current, names) {
    if (!options.includes(current))
        options.push(current);
    return options.map(v => ({ label: names[v] ?? String(v), value: String(v), current: v === current }));
}

// The rows of one monitor (as `drift-displays state` gives it): { key, title, description,
// options: [{ label, value, current }] }. `key` and a value are what `drift-displays try` takes.
function controls(m) {
    if (!isActive(m))
        return [];
    const hw = m.hardwareDetails || {};
    const rows = [
        { key: "mode", title: "Resolution", options: resolutions(m) },
        { key: "mode", title: "Refresh rate", options: rates(m) },
        { key: "scale", title: "Scale", options: scales(m) },
        { key: "transform", title: "Rotation", options: choice([0, 1, 2, 3], m.transform || 0, TURNS) }
    ];
    if (hw.vrrCapable)
        rows.push({ key: "vrr", title: "Variable refresh rate (VRR)", options: choice([0, 1, 2], m.settings.vrr, { 0: "Off", 1: "Always", 2: "Fullscreen", 3: "Games" }) });
    rows.push({ key: "cm", title: "Colour", description: hw.hdr ? "HDR here means the whole desktop; games switch to HDR on their own." : "",
        options: choice(hw.hdr ? ["srgb", "edid", "hdr"] : ["srgb", "edid"], m.settings.cm, { srgb: "SDR", edid: "SDR, EDID colours", wide: "Wide", hdr: "HDR", hdredid: "HDR, EDID colours", auto: "Automatic" }) });
    rows.push({ key: "bitdepth", title: "Colour depth", options: choice([8, 10], m.settings.bitdepth, { 8: "8-bit", 10: "10-bit" }) });
    return rows;
}

// What changes the page: everything else in Hyprland's list (focus, workspaces) moves all the time.
function signature(monitors) {
    return JSON.stringify(monitors.map(m => [m.id_description, m.width, m.height, m.refreshRate, m.x, m.y, m.scale, m.disabled, m.currentFormat, m.colorManagementPreset, m.vrr, m.settings, m.transform, m.mirror_description, m.overridden_by ?? null]));
}

// A later file of the Hyprland config that sets this monitor too (drift-displays state,
// `overridden_by`): what is kept here goes back at the next reload. `maybe`: a rule under a
// condition of that file, named only while it is in effect. "" when there is none.
function overridden(m) {
    const o = m?.overridden_by;
    if (!o)
        return "";
    return o.maybe
        ? `${o.name} sets this monitor now, under a condition of its own, and wins over what is kept here while it holds (${o.path}, line ${o.line}).`
        : `${o.name} sets this monitor too and wins at the next reload (${o.path}, line ${o.line}).`;
}

// Whether a Hyprland Lua config loads monitors.lua, itself or through Drift's module (a
// commented-out line doesn't count).
function loadsMonitors(text) {
    return /^[^-\n]*?(?:require\s*\(?\s*|pcall\s*\(\s*require\s*,\s*)["'](?:monitors|drift)["']/m.test(String(text));
}

// The display profiles these monitors can switch to (`drift-displays state`'s `profiles`), as rows:
// their own first ("Standard"), the built-in "Laptop only", then the named ones.
function profileRows(profiles) {
    const inUse = profiles?.in_use ?? "";
    return (profiles?.choices ?? []).map(c => {
        const own = c.name === "";
        const builtIn = !own && !c.stored;
        return {
            name: c.name,
            label: own ? "Standard" : c.name,
            inUse: c.name === inUse,
            stored: c.stored,
            removable: c.stored && !own,
            subtitle: own ? (c.stored ? "Comes back whenever this set of monitors is connected." : "Not saved yet: keep a change, or save what they show now.")
                : builtIn ? "The laptop's screen alone, the other monitors off."
                : "Stays chosen for this set of monitors until you pick another."
        };
    });
}

// ---- Arranging by dragging ----
// The active monitors as logical rectangles: { id, label, x, y, w, h }, what the page drags. A
// dragged one snaps to a place where it touches another edge to edge and covers none; the whole
// arrangement must hang together (no monitor apart). `layoutValue` is what `try … layout` takes.

function rects(list) {
    return list.filter(isActive).map(m => Object.assign({ id: m.id_description, label: name(m), x: m.x, y: m.y }, size(m)));
}

function covers(a, b) {
    return a.x < b.x + b.w - 1 && b.x < a.x + a.w - 1 && a.y < b.y + b.h - 1 && b.y < a.y + a.h - 1;
}

function touch(a, b) {
    const side = (Math.abs(a.x + a.w - b.x) <= 1 || Math.abs(b.x + b.w - a.x) <= 1) && a.y < b.y + b.h && b.y < a.y + a.h;
    const level = (Math.abs(a.y + a.h - b.y) <= 1 || Math.abs(b.y + b.h - a.y) <= 1) && a.x < b.x + b.w && b.x < a.x + a.w;
    return side || level;
}

// "" when the arrangement can be saved, else why not.
function problem(rs) {
    for (let i = 0; i < rs.length; i++)
        for (let j = i + 1; j < rs.length; j++)
            if (covers(rs[i], rs[j]))
                return rs[i].label + " and " + rs[j].label + " would cover each other.";
    if (rs.length > 1) {
        const seen = [rs[0]], todo = [rs[0]];
        while (todo.length) {
            const a = todo.pop();
            for (const b of rs)
                if (seen.indexOf(b) < 0 && touch(a, b)) {
                    seen.push(b);
                    todo.push(b);
                }
        }
        const apart = rs.find(r => seen.indexOf(r) < 0);
        if (apart)
            return apart.label + " would stand apart: let it touch another monitor.";
    }
    return "";
}

function moved(rs, id, x, y) {
    return rs.map(r => r.id === id ? Object.assign({}, r, { x: Math.round(x), y: Math.round(y) }) : r);
}

// Every place for `id` next to another monitor (sides, both ends, centred, and the spot along the
// edge nearest to (x, y)) where the arrangement would be fine.
function places(rs, id, x, y) {
    const me = rs.find(r => r.id === id);
    const out = [];
    const clamp = (v, lo, hi) => Math.max(lo, Math.min(hi, v));
    for (const o of rs) {
        if (o.id === id)
            continue;
        const ys = [o.y, o.y + o.h - me.h, o.y + Math.round((o.h - me.h) / 2), clamp(y, o.y - me.h + 1, o.y + o.h - 1)];
        const xs = [o.x, o.x + o.w - me.w, o.x + Math.round((o.w - me.w) / 2), clamp(x, o.x - me.w + 1, o.x + o.w - 1)];
        for (const py of ys)
            out.push([o.x + o.w, py], [o.x - me.w, py]);
        for (const px of xs)
            out.push([px, o.y + o.h], [px, o.y - me.h]);
    }
    return out.filter(p => problem(moved(rs, id, p[0], p[1])) === "");
}

// Where a drop at (x, y) lands: the nearest fine place, an edge in line with another's within
// `pull` pixels taken over; the drop itself when nothing fits (problem() then says why).
function snap(rs, id, x, y, pull) {
    const near = p => (p[0] - x) * (p[0] - x) + (p[1] - y) * (p[1] - y);
    const best = places(rs, id, x, y).sort((a, b) => near(a) - near(b))[0];
    if (!best)
        return moved(rs, id, x, y);
    let [bx, by] = best;
    const me = rs.find(r => r.id === id);
    for (const o of rs) {
        if (o.id === id)
            continue;
        for (const edge of [o.y, o.y + o.h - me.h])
            if (Math.abs(by - edge) <= (pull || 0) && problem(moved(rs, id, bx, edge)) === "")
                by = edge;
        for (const edge of [o.x, o.x + o.w - me.w])
            if (Math.abs(bx - edge) <= (pull || 0) && problem(moved(rs, id, edge, by)) === "")
                bx = edge;
    }
    return moved(rs, id, bx, by);
}

// The arrow keys: the nearest fine place in that direction ("left", "right", "up", "down").
function step(rs, id, dir) {
    const me = rs.find(r => r.id === id);
    const ahead = p => dir === "left" ? me.x - p[0] : dir === "right" ? p[0] - me.x : dir === "up" ? me.y - p[1] : p[1] - me.y;
    const across = p => dir === "left" || dir === "right" ? Math.abs(p[1] - me.y) : Math.abs(p[0] - me.x);
    // A real move (a quarter of the monitor at least), staying in line counts three times the way.
    const least = Math.min(me.w, me.h) / 4;
    const cost = p => ahead(p) + 3 * across(p);
    const best = places(rs, id, me.x, me.y).filter(p => ahead(p) >= least).sort((a, b) => cost(a) - cost(b))[0];
    return best ? moved(rs, id, best[0], best[1]) : rs;
}

// Whether `rs` differs from the monitors' places now.
function changed(rs, list) {
    return rects(list).some(r => {
        const n = rs.find(o => o.id === r.id);
        return !n || n.x - rs.reduce((v, o) => Math.min(v, o.x), Infinity) !== r.x - rects(list).reduce((v, o) => Math.min(v, o.x), Infinity)
            || n.y - rs.reduce((v, o) => Math.min(v, o.y), Infinity) !== r.y - rects(list).reduce((v, o) => Math.min(v, o.y), Infinity);
    });
}

function layoutValue(rs) {
    const out = {};
    rs.forEach(r => out[r.id] = [r.x, r.y]);
    return JSON.stringify(out);
}

// The rectangles fitted into width × height: { scale, ox, oy, x0, y0 } to draw and to read a drop back.
function fit(rs, width, height) {
    if (!rs.length || width <= 0 || height <= 0)
        return { scale: 1, ox: 0, oy: 0, x0: 0, y0: 0 };
    const x0 = Math.min(...rs.map(r => r.x)), y0 = Math.min(...rs.map(r => r.y));
    const x1 = Math.max(...rs.map(r => r.x + r.w)), y1 = Math.max(...rs.map(r => r.y + r.h));
    const k = Math.min(width / (x1 - x0), height / (y1 - y0));
    return { scale: k, ox: (width - (x1 - x0) * k) / 2, oy: (height - (y1 - y0) * k) / 2, x0, y0 };
}
