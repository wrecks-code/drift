.pragma library

// Where the chips of Settings → Bar → Layout sit (BarLayoutEditor.qml): pure functions
// (tests/unit/barchips.test.mjs). A chip is known by its key: a widget's id, a mark's id with a
// number ("separator#3"), so a chip keeps its item while it moves.

var zones = ["left", "center", "right"];

function idOf(key) {
    return key.replace(/[#+].*$/, "");
}

// The layout as keys: `before` (the keys now; null at first) carried over to `layout` ({ zone: [id] }),
// each mark keeping its key where one of its kind stood in that zone, else taking any left over.
function rekey(before, layout) {
    var old = {};
    zones.forEach(function (z) { old[z] = before ? before[z].filter(function (k) { return k !== idOf(k); }) : []; });
    var top = [].concat(old.left, old.center, old.right).reduce(function (n, k) { return Math.max(n, Number(k.split("#")[1])); }, 0);
    var take = function (list, id) {
        for (var i = 0; i < list.length; i++)
            if (idOf(list[i]) === id)
                return list.splice(i, 1)[0];
        return "";
    };
    var mark = function (id) { return id === "separator" || id === "spacer"; };
    var out = {};
    zones.forEach(function (z) { out[z] = layout[z].map(function (id) { return mark(id) ? take(old[z], id) || { id: id } : id; }); });
    zones.forEach(function (z) {
        out[z] = out[z].map(function (k) {
            return typeof k === "string" ? k : take(old.left, k.id) || take(old.center, k.id) || take(old.right, k.id) || k.id + "#" + (++top);
        });
    });
    return out;
}

function freshKey(slots, id) {
    return id + "#" + (1 + zones.reduce(function (n, z) {
        return slots[z].reduce(function (m, k) { return Math.max(m, Number(k.split("#")[1]) || 0); }, n);
    }, 0));
}

function ids(slots) {
    var out = {};
    zones.forEach(function (z) { out[z] = slots[z].map(idOf); });
    return out;
}

// { zone, index } of a key; null when it is not on the bar.
function find(slots, key) {
    for (var i = 0; i < zones.length; i++) {
        var at = slots[zones[i]].indexOf(key);
        if (at >= 0)
            return { zone: zones[i], index: at };
    }
    return null;
}

// The slots with `key` at `to` ({ zone, index }, the index counted without it), or without it (null).
function put(slots, key, to) {
    var out = {};
    zones.forEach(function (z) { out[z] = slots[z].filter(function (k) { return k !== key; }); });
    if (to)
        out[to.zone].splice(Math.max(0, Math.min(to.index, out[to.zone].length)), 0, key);
    return out;
}

// One place on (`by` 1) or back (-1); past a zone's end into the next. null at the bar's ends.
function stepped(slots, from, by) {
    var z = zones.indexOf(from.zone), index = from.index + by;
    if (index >= 0 && index < slots[from.zone].length)
        return { zone: from.zone, index: index };
    var next = zones[z + by];
    return next ? { zone: next, index: by > 0 ? 0 : slots[next].length } : null;
}

// `widths` in lines no wider than `room`, `m` { chip (a chip's height), gap, lineGap }: each cell's
// { x, y, w, line }, and the block's height (one line when empty). `align`: "left", "center" or
// "right"; `m.middle` (the room's half without it) is where "center" centres; `pin`: the cell whose
// middle sits there while all is one line and both sides fit (Time, as on the bar), -1 for none.
function flow(widths, room, align, pin, m) {
    var middle = m.middle === undefined ? room / 2 : m.middle;
    var lines = [[]], used = 0;
    widths.forEach(function (w, i) {
        var line = lines[lines.length - 1];
        if (line.length > 0 && used + m.gap + w > room) {
            lines.push(line = []);
            used = 0;
        }
        used += (line.length > 0 ? m.gap : 0) + w;
        line.push(i);
    });
    var cells = [];
    lines.forEach(function (line, n) {
        var total = line.reduce(function (s, i) { return s + widths[i]; }, 0) + m.gap * Math.max(0, line.length - 1);
        var x = align === "left" ? 0 : align === "right" ? room - total : Math.min(middle - total / 2, room - total);
        if (pin >= 0 && lines.length === 1) {
            var before = widths.slice(0, pin).reduce(function (s, w) { return s + w + m.gap; }, 0) + widths[pin] / 2;
            if (before <= middle && total - before <= room - middle)
                x = middle - before;
        }
        x = Math.max(0, Math.round(x));
        line.forEach(function (i) {
            cells[i] = { x: x, y: n * (m.chip + m.lineGap), w: widths[i], line: n };
            x += widths[i] + m.gap;
        });
    });
    return { cells: cells, height: lines.length * m.chip + (lines.length - 1) * m.lineGap };
}

// The place among `cells` (flow's, without the dragged chip) for a chip held at x, y.
function indexAt(cells, x, y, m) {
    if (cells.length === 0)
        return 0;
    var last = cells[cells.length - 1].line;
    var line = Math.max(0, Math.min(last, Math.floor((y + m.lineGap / 2) / (m.chip + m.lineGap))));
    return cells.filter(function (c) { return c.line < line || (c.line === line && c.x + c.w / 2 < x); }).length;
}

// The arrow keys between chips: `spots` { key: { x, y, w } }, from `key` one line up (`by` -1) or
// down (1) to the chip whose middle is nearest; "" when there is no line there.
function lineStep(spots, key, by) {
    var from = spots[key];
    if (!from)
        return "";
    var mid = function (s) { return s.x + s.w / 2; };
    var best = "";
    Object.keys(spots).forEach(function (k) {
        var s = spots[k];
        if ((s.y - from.y) * by <= 0)
            return;
        var b = spots[best];
        if (!b || Math.abs(s.y - from.y) < Math.abs(b.y - from.y) || (s.y === b.y && Math.abs(mid(s) - mid(from)) < Math.abs(mid(b) - mid(from))))
            best = k;
    });
    return best;
}
