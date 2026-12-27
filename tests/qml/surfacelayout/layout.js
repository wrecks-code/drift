// The generic layout checks of a surface on real-shaped content, as tests/qml/settingslayout
// has them for the settings pages, for any item tree: a popout card, a notification popup.
// measure(root, where, wordWidth, note) looks at everything shown under `root` and calls
// note(kind, what) for each problem; wordWidth(word, font) is the caller's TextMetrics.
// KINDS lists every kind it reports, so a suite can check each one (an empty list passes).

.pragma library

var KINDS = ["text wider than its box, no elide or wrap", "text outside its box", "text on its box's edge",
    "a word cut across lines", "boxes of one group with unequal heights", "a segment or pill on more than one line",
    "a label off centre in its segment", "rows on top of each other"];

function find(item, pred, out) {
    out = out || [];
    var kids = item.children || [];
    for (var i = 0; i < kids.length; i++) {
        if (pred(kids[i]))
            out.push(kids[i]);
        find(kids[i], pred, out);
    }
    return out;
}
// Shown, and every ancestor up to `top` shown too.
function shown(item, top) {
    for (var p = item; p && p !== top; p = p.parent)
        if (!p.visible || p.opacity === 0 || p.width <= 0 || p.height <= 0)
            return false;
    return true;
}
// A clipping ancestor below `top`: what is outside it is cut, not spilled. `sideways`: a text too
// wide for its own width, which a scrolling view's clip (a Flickable, a list: it has contentY) does
// not excuse: that clip cuts rows scrolled away, a text pushed out of its row still shows cut at the
// list's edge (the switcher's cells, once they scroll).
function clipped(item, top, sideways) {
    for (var p = item.parent; p && p !== top; p = p.parent)
        if (p.clip && !(sideways && p.contentY !== undefined))
            return true;
    return false;
}
// A rounded or bordered rectangle: a segment, a pill, a tile.
function isBox(p) {
    return p.radius !== undefined && p.border !== undefined && (p.radius > 0 || p.topLeftRadius > 0 || p.topRightRadius > 0 || p.border.width > 0) && p.width > 0 && p.height > 0;
}
function boxOf(item, top) {
    for (var p = item.parent; p && p !== top; p = p.parent)
        if (isBox(p))
            return p;
    return null;
}
function isText(c) {
    return c.text !== undefined && typeof c.text === "string" && c.font !== undefined && c.elide !== undefined && c.wrapMode !== undefined && c.lineCount !== undefined;
}
// A Material icon (kit/qs MaterialIcon): a Text in the symbols font, drawn at its own width.
function isIcon(c) {
    return isText(c) && c.font.family === "Material Symbols Rounded";
}
// The part of a text that holds glyphs: [left, right] in its own coordinates.
function inked(c) {
    var w = isIcon(c) ? c.width : Math.min(c.width, c.contentWidth || c.width);
    var ax = c.horizontalAlignment === 4 /* AlignHCenter */ ? (c.width - w) / 2 : c.horizontalAlignment === 2 /* AlignRight */ ? c.width - w : 0;
    return [ax, ax + w];
}
function short(text) {
    return "\"" + String(text).slice(0, 40) + "\"";
}

function measure(root, where, wordWidth, note) {
    var texts = find(root, function (c) { return isText(c) && c.text !== "" && shown(c, root); });
    for (var i = 0; i < texts.length; i++) {
        var c = texts[i];
        var what = where + " " + short(c.text);
        if (!isIcon(c) && c.elide === 3 /* ElideNone (0 is ElideLeft) */ && c.wrapMode === 0 /* NoWrap */ && c.implicitWidth > c.width + 1 && !clipped(c, root, true))
            note("text wider than its box, no elide or wrap", what + ": " + Math.round(c.implicitWidth) + " in " + Math.round(c.width));
        // Its own box (the nearest rounded or bordered rectangle): the text stays inside it.
        var box = boxOf(c, root);
        if (box && !clipped(c, box)) {
            var ink = inked(c);
            var tl = c.mapToItem(box, ink[0], 0);
            var h = Math.min(c.height, c.contentHeight || c.height);
            if (tl.x < -0.5 || tl.x + ink[1] - ink[0] > box.width + 0.5 || tl.y < -0.5 || tl.y + h > box.height + 0.5)
                note("text outside its box", what + ": " + Math.round(tl.x) + ".." + Math.round(tl.x + ink[1] - ink[0]) + " in " + Math.round(box.width) + "x" + Math.round(box.height));
            // ... and off its edge: a pill or segment keeps padding beside its text.
            else if (box.width < 400 && box.height < 90 && (tl.x < 2 || tl.x + ink[1] - ink[0] > box.width - 2))
                note("text on its box's edge", what + ": " + Math.round(tl.x) + ".." + Math.round(tl.x + ink[1] - ink[0]) + " in " + Math.round(box.width));
        }
        // A word cut across two lines: its own width is more than the box's (a word wider than the
        // whole surface fits no layout of it: the fixture's 300-character title, which elides).
        if (c.wrapMode !== 0 && c.lineCount > 1 && c.textFormat !== 1 /* RichText */ && c.textFormat !== 3 /* StyledText */) {
            var longest = c.text.split(/\s+/).reduce(function (a, b) { return b.length > a.length ? b : a; }, "");
            var ww = longest.length > 1 ? wordWidth(longest, c.font) : 0;
            if (ww > c.width + 1 && ww <= root.width)
                note("a word cut across lines", what + ": \"" + longest.slice(0, 30) + "\" " + Math.round(wordWidth(longest, c.font)) + " in " + Math.round(c.width));
        }
    }

    // The boxes of one group (pills side by side, with a label: not round icon buttons beside a
    // readout): one height, one line each.
    var groups = new Map();
    var boxes = find(root, function (c) {
        return isBox(c) && shown(c, root) && c.parent && c.parent.spacing !== undefined && (c.parent.columns !== undefined || c.parent.layoutDirection !== undefined)
            && find(c, function (t) { return isText(t) && t.text !== "" && !isIcon(t); }).length > 0;
    });
    for (var b = 0; b < boxes.length; b++) {
        if (!groups.has(boxes[b].parent))
            groups.set(boxes[b].parent, []);
        groups.get(boxes[b].parent).push(boxes[b]);
    }
    groups.forEach(function (list) {
        if (list.length < 2)
            return;
        var hs = list.map(function (x) { return Math.round(x.height); });
        if (Math.max.apply(null, hs) - Math.min.apply(null, hs) > 1)
            note("boxes of one group with unequal heights", where + ": " + hs.join("/") + " (" + list.map(function (x) { var t = find(x, isText)[0]; return t ? String(t.text).slice(0, 14) : String(x).slice(0, 24); }).join(", ") + ")");
        list.filter(function (x) { return x.height < 60; }).forEach(function (x) {
            find(x, function (t) { return isText(t) && t.text !== "" && shown(t, x) && t.lineCount > 1; }).forEach(function (t) {
                note("a segment or pill on more than one line", where + " " + short(t.text) + ": " + t.lineCount + " lines");
            });
        });
    });

    // Segments: the cells of a row, each holding a box and a label (an icon, a name). Every
    // label has the same room before and after it inside its box, within 1 px; in a choice of two to
    // four (Segments) that room is the same across the row too. Not a calendar's week of seven,
    // whose fixed day cells centre one and two digits each.
    var rows = new Map();
    find(root, function (c) {
        return shown(c, root) && c.parent && c.parent.spacing !== undefined && c.parent.layoutDirection !== undefined
            && Array.prototype.some.call(c.children || [], isBox);
    }).forEach(function (cell) {
        var frame = Array.prototype.filter.call(cell.children, isBox)[0];
        var parts = find(cell, function (t) { return isText(t) && t.text !== "" && shown(t, cell) && boxOf(t, cell) === null; });
        if (!parts.some(function (t) { return !isIcon(t); }))
            return;
        var lo = Infinity, hi = -Infinity;
        parts.forEach(function (t) {
            var ink = inked(t);
            var at = t.mapToItem(frame, ink[0], 0).x;
            lo = Math.min(lo, at);
            hi = Math.max(hi, at + ink[1] - ink[0]);
        });
        if (!rows.has(cell.parent))
            rows.set(cell.parent, []);
        rows.get(cell.parent).push({ name: parts.filter(function (t) { return !isIcon(t); })[0].text, before: lo, after: frame.width - hi });
    });
    rows.forEach(function (list) {
        var off = list.filter(function (g) { return Math.abs(g.before - g.after) > 1; });
        var gaps = [].concat.apply([], list.map(function (g) { return [g.before, g.after]; }));
        if (off.length > 0 || list.length >= 2 && list.length <= 4 && Math.max.apply(null, gaps) - Math.min.apply(null, gaps) > 1)
            note("a label off centre in its segment", where + " " + list.map(function (g) { return short(g.name) + " " + Math.round(g.before) + "/" + Math.round(g.after); }).join(", "));
    });

    // Rows of one column (PopoutRow and the like, they have `activated`): none on top of the next.
    var byParent = new Map();
    find(root, function (c) { return typeof c.activated === "function" && shown(c, root); }).forEach(function (r) {
        if (!byParent.has(r.parent))
            byParent.set(r.parent, []);
        byParent.get(r.parent).push(r);
    });
    byParent.forEach(function (list) {
        list.sort(function (a, b) { return a.y - b.y; });
        for (var i = 1; i < list.length; i++) {
            var a = list[i - 1], z = list[i];
            if (a.x < z.x + z.width && z.x < a.x + a.width && z.y < a.y + a.height - 0.5)
                note("rows on top of each other", where + ": " + Math.round(a.y + a.height - z.y) + " px");
        }
    });
}
