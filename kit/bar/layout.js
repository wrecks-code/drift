.pragma library
.import "../qs/settings.js" as DS

// The bar's layout: three zones of items, each a widget id, a separator or a spacer, as the
// settings store them (arrays, driftBar leftItems / centerItems / rightItems), the edits
// Settings makes to it, and how the bar spaces what it shows (`arrange`). "unused" is every
// widget in no zone.

// The bar's own widgets: no part of their own, Settings → Bar is their page.
var own = [
    { id: "workspaces", name: "Workspaces", icon: "more_horiz", page: "driftBar", what: "A dot for each workspace of the monitor" },
    { id: "tray", name: "Tray", icon: "apps", page: "driftBar", what: "Icons of running apps" }
];

// Items that are no widget: any number of each, anywhere. A separator is a mark (Settings → Bar:
// dot, line or nothing) with the spacing on each side; a spacer takes the free room of its zone.
var marks = [
    { id: "separator", name: "Separator", icon: "more_vert" },
    { id: "spacer", name: "Spacer", icon: "space_bar" }
];
function isMark(id) {
    return id === "separator" || id === "spacer";
}

// Every built-in widget: the bar's own, then the widget parts (kit/qs/Parts) by name, each with
// the page its right click opens (the part's store id). { id, name, icon, page }
function widgets(parts) {
    return own.concat((parts || []).filter(function (p) { return p.kind === "widget"; }).map(function (p) {
        return { id: p.id, name: p.name, icon: p.icon, page: p.store };
    }).sort(function (a, b) { return a.name.localeCompare(b.name); }));
}
var zones = ["left", "center", "right"];

// The settings key of a zone: leftItems, centerItems, rightItems.
function key(zone) {
    return zone + "Items";
}

// A stored zone: an array, or the older comma text.
function parse(stored) {
    return DS.list(stored);
}

// What a zone is stored as: an array; an empty zone is [] (unset or "" reads as the default).
function serialize(list) {
    return list.slice();
}

// The layout in a store's values (`conf`: the bar's settings over their defaults).
function read(conf) {
    var out = {};
    zones.forEach(function (z) { out[z] = parse(conf[key(z)]); });
    return out;
}

// What to store for `next`: { key: array } for each zone that differs from `layout`.
function changes(layout, next) {
    var out = {};
    zones.forEach(function (z) {
        if (next[z].join() !== layout[z].join())
            out[key(z)] = serialize(next[z]);
    });
    return out;
}

// `ids`: every widget the bar knows (built in and drop-ins).
function unused(layout, ids) {
    var used = [].concat(layout.left, layout.center, layout.right);
    return ids.filter(function (id) { return used.indexOf(id) < 0; });
}

// The zone a widget sits in, "" when it is off the bar.
function zoneOf(layout, id) {
    return zones.filter(function (z) { return layout[z].indexOf(id) >= 0; })[0] || "";
}

// Moves one item: the one at `from` ({ zone, index }; null for one from the tray) to `to`
// ({ zone, index }, the index counted without the moved item; zone "unused" takes it off the
// bar). A widget is never on the bar twice: put somewhere, it leaves where it was.
function place(layout, id, from, to) {
    var next = {};
    zones.forEach(function (z) { next[z] = layout[z].slice(); });
    if (from && next[from.zone] && next[from.zone][from.index] === id)
        next[from.zone].splice(from.index, 1);
    else if (!isMark(id))
        zones.forEach(function (z) { next[z] = next[z].filter(function (i) { return i !== id; }); });
    if (to && next[to.zone])
        next[to.zone].splice(Math.max(0, Math.min(to.index, next[to.zone].length)), 0, id);
    return next;
}

// A widget to `zone` at `index` (counted without it), or off the bar with zone "unused".
function move(layout, id, zone, index) {
    return place(layout, id, null, { zone: zone, index: index });
}

// Puts a widget back on the bar where it belongs: in its zone of `home` (the default layout),
// after the neighbours it has there and as many of the separators and spacers that stand right
// before it there; a widget `home` doesn't place goes to the end of `zone` (a drop-in's
// widget.json says which; right if it says nothing).
function turnOn(layout, id, home, zone) {
    if (zoneOf(layout, id) !== "")
        return layout;
    var z = zoneOf(home, id);
    if (z === "") {
        var to = zones.indexOf(zone) >= 0 ? zone : "right";
        return move(layout, id, to, layout[to].length);
    }
    var mine = home[z].indexOf(id);
    var before = home[z].slice(0, mine).filter(function (i) { return !isMark(i); });
    var at = layout[z].reduce(function (n, i, k) { return before.indexOf(i) >= 0 ? k + 1 : n; }, 0);
    for (var k = mine - 1; k >= 0 && isMark(home[z][k]) && at < layout[z].length && isMark(layout[z][at]); k--)
        at++;
    return move(layout, id, z, at);
}

// How the bar shows one zone. `present[i]`: the widget at i has room now (ignored for marks).
// For each item { id, shown, close, joinsBefore, joinsAfter, from, to }:
// - a widget shows while it has room. `close`: the item shown before it is a widget too (the
//   bar leaves the small pill gap between them); `joinsBefore` / `joinsAfter`: its neighbours
//   shown are widgets (one soft background runs across them).
// - a separator shows between two widgets that have room, once however many stand there (a
//   widget without room in between counts as none): `from` and `to` are those two widgets.
// - a spacer always shows.
function arrange(items, present) {
    var out = items.map(function (id, i) {
        return { id: id, shown: id === "spacer" || (!isMark(id) && !!present[i]), close: false, joinsBefore: false, joinsAfter: false, from: -1, to: -1 };
    });
    var widget = -1, mark = -1;
    out.forEach(function (o, i) {
        if (o.id === "separator") {
            if (widget >= 0 && mark < 0)
                mark = i;
        } else if (o.shown && o.id !== "spacer") {
            if (mark >= 0) {
                out[mark].shown = true;
                out[mark].from = widget;
                out[mark].to = i;
            }
            widget = i;
            mark = -1;
        }
    });
    var prev = null;
    out.forEach(function (o) {
        if (!o.shown)
            return;
        if (prev && !isMark(o.id) && !isMark(prev.id)) {
            o.close = true;
            o.joinsBefore = true;
            prev.joinsAfter = true;
        }
        prev = o;
    });
    return out;
}

// Narrow bars (docs/WIDGETS.md, "Narrow bars"). A bar has two halves, each from the screen centre
// to one end of the strip: the left zone with the centre zone up to Time's colon, and the centre
// zone from the colon on with the right zone (without Time in the centre zone, its middle; each
// centre item then counts half in both). While a half does not fit, its widgets with a short form
// fold to it, then drop out, one step at a time, in `halves()` order: from the bar's end inward
// (the side zone from its outer end, then the centre zone from its outer end up to Time). The
// widgets placed next to the clock keep their full form longest. Widgets without a short form
// (Time, Date, the bell, Quick Settings, the tray, the workspaces) never fold or drop.

// The px of room an unfold needs beyond the full width it had when it folded: widths that change
// by a few pixels (numbers) don't fold and unfold it in turn.
var foldMargin = 12;

// The items of each half in fold order: `cells` { left, center, right } (each in bar order, the
// slots of the widgets with a short form and Time), `pivot` the index of Time in `center` (-1:
// none). { left: [{ item, weight }], right: [...] }; weight 0.5 for centre items without Time.
function halves(cells, pivot) {
    var centre = cells.center || [];
    function part(list, weight) {
        return list.map(function (item) { return { item: item, weight: weight }; });
    }
    var cl = pivot >= 0 ? centre.slice(0, pivot) : centre.slice();
    var cr = pivot >= 0 ? centre.slice(pivot + 1) : centre.slice();
    var w = pivot >= 0 ? 1 : 0.5;
    return {
        left: part(cells.left || [], 1).concat(part(cl, w)),
        right: part((cells.right || []).slice().reverse(), 1).concat(part(cr.reverse(), w))
    };
}

// One half: { need (its width now, px), room (px), items } with each item in fold order
// { weight, present (the pill wants to show), canFold (it is not set to Compact), state (now:
// 0 full, 1 folded, 2 dropped), cur (its width now), nat (its natural width, laid out even while
// dropped; 0: not known), short (its folded width once seen, -1),
// full (its full width while folded: the one it had when it folded, moved by what its folded
// content changed since, Slot.fullForm; -1) }. A half's state is one number, its level:
// the first steps fold the items that can, in order; the next ones drop every item, in the same
// order.
function steps(items) {
    return items.filter(function (it) { return it.canFold; }).length + items.length;
}

// Item `i`'s state at `level`: 0 full, 1 folded, 2 dropped.
function stateAt(items, i, level) {
    var folds = 0, at = -1;
    items.forEach(function (it, k) {
        if (it.canFold) {
            if (k === i)
                at = folds;
            folds++;
        }
    });
    if (level > folds + i)
        return 2;
    return at >= 0 && level > at ? 1 : 0;
}

// The width an item will take in `state`. Its full width is the one it had when it folded, never
// the narrower one it has while folded (that is the hysteresis); a short form not seen yet counts
// as `guess` (an icon alone), so a first fold never folds more than it must.
function planned(it, state, guess) {
    if (!it.present || state === 2)
        return 0;
    // A dropped pill is 0 px wide now: what it will take is its natural width (`nat`, its content
    // laid out while out of the bar, in the form it has now), else an icon. Counted as 0 px it came
    // back, showed for one frame and dropped again, every time the bar settled.
    var nat = it.nat > 0 ? it.nat : 0;
    var seen = it.state === 2 ? Math.max(nat, guess) : it.cur;
    var narrow = it.short >= 0 ? it.short : Math.min(seen, guess);
    if (it.short < 0 && it.state === 2)
        narrow = seen;
    if (state === 1)
        return narrow;
    if (it.state === 0)
        return it.cur;
    // Back from folded (or dropped): its full width; one set to Compact is short when it shows.
    return it.canFold ? Math.max(it.full, it.cur, nat) : narrow;
}

// The half's width at `level`.
function need(half, level, guess) {
    return half.items.reduce(function (n, it, i) {
        return n + it.weight * (planned(it, stateAt(half.items, i, level), guess) - it.cur);
    }, half.need);
}

// The level after this look at the half: one step further at once for as long as it does not
// fit; back only once the bar is `settled` (nothing moved for a while), and only while the step
// back fits with its full width and `foldMargin` to spare.
function fit(half, level, settled, guess) {
    var top = steps(half.items);
    level = Math.max(0, Math.min(level, top));
    while (level < top && need(half, level, guess) > half.room)
        level++;
    if (settled)
        while (level > 0 && need(half, level - 1, guess) <= half.room - foldMargin)
            level--;
    return level;
}
