.pragma library

// How the switcher's grid fits its monitor: the previews shrink (more columns, fewer rows)
// until every row fits the height, down to the smallest preview; below that the grid keeps that
// size and scrolls. n windows; ph the preview height of the chosen size; extra the title row under
// each preview; gap between cells; w and h the room for the grid; minPh the smallest preview.
// Returns { ph, cardW, cols, rows, gridH, viewH, scroll }.
function layout(n, ph, extra, gap, w, h, minPh) {
    var p = Math.max(1, Math.round(ph));
    var floor = Math.max(1, Math.min(p, Math.round(minPh)));
    for (;;) {
        var cardW = Math.round(p * 16 / 9);
        var cols = Math.max(1, Math.min(Math.max(1, n), Math.floor((w + gap) / (cardW + gap))));
        var rows = Math.max(1, Math.ceil(n / cols));
        var gridH = rows * (p + extra) + (rows - 1) * gap;
        if (gridH <= h || p <= floor)
            return {
                ph: p,
                cardW: cardW,
                cols: cols,
                rows: rows,
                gridH: gridH,
                viewH: Math.min(gridH, Math.max(p + extra, h)),
                scroll: gridH > Math.max(p + extra, h)
            };
        p = Math.max(floor, Math.floor(p * 0.92));
    }
}

// The contentY that brings row `row` into a view of height viewH, from where it is now (y).
function keepInView(y, row, ph, extra, gap, viewH, gridH) {
    var top = row * (ph + extra + gap);
    var bottom = top + ph + extra;
    var pad = gap; // the selection ring and zoom stand out a little
    if (top - pad < y)
        y = top - pad;
    else if (bottom + pad > y + viewH)
        y = bottom + pad - viewH;
    return Math.max(0, Math.min(Math.max(0, gridH - viewH), y));
}
