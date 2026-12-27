.pragma library

// One key table for every surface with a list or grid (STANDARDS → Behaviour). A
// surface maps a key to its own objects and keeps Enter and Escape; this says what the key means.
//
// target({ key, modifiers, selected, count, page, column, row }) gives
//   { kind: "step", by, select } Tab, Down: the next entry; Shift+Tab, Up: the one before; round
//                               at the ends (from nothing selected: the first / the last); `by` ±1
//   { kind: "page", select }    Page Down / Page Up: `page` entries on / back (6 by default; a
//                               column or row in a grid, `count` for a short menu); stops at the ends
//   { kind: "end", select }     Home / End: the first / the last entry
//   { kind: "column", select }  Left / Right in a grid of columns `column` entries tall; stops at
//                               the ends. With `row: true` (entries side by side) they step as Up/Down.
//   { kind: "section", by }     Ctrl+Tab / Ctrl+Shift+Tab: the second axis, +1 or -1
// or null: a key that is none of these (Left/Right without `column` or `row` stay the surface's),
// or no entries for a move.

var PAGE = 6;

// i + by, round at the ends of n entries; from nothing selected (i < 0) the first or the last.
function wrap(i, by, n) {
    if (n <= 0)
        return -1;
    if (i < 0)
        return by > 0 ? 0 : n - 1;
    return (((i + by) % n) + n) % n;
}

function clamp(i, n) {
    return Math.max(0, Math.min(n - 1, i));
}

function target(o) {
    const key = o.key;
    const mods = o.modifiers || 0;
    const n = o.count || 0;
    const sel = o.selected === undefined || o.selected === null ? -1 : o.selected;
    const tab = key === Qt.Key_Tab || key === Qt.Key_Backtab;
    const back = key === Qt.Key_Backtab || (mods & Qt.ShiftModifier) !== 0;
    if (tab && (mods & Qt.ControlModifier))
        return { kind: "section", by: back ? -1 : 1 };
    if (n <= 0)
        return null;
    const at = Math.max(0, sel);
    if (tab)
        return { kind: "step", by: back ? -1 : 1, select: wrap(sel, back ? -1 : 1, n) };
    if (key === Qt.Key_Down || key === Qt.Key_Up) {
        const by = key === Qt.Key_Down ? 1 : -1;
        return { kind: "step", by: by, select: wrap(sel, by, n) };
    }
    if (key === Qt.Key_PageDown || key === Qt.Key_PageUp) {
        const page = o.page > 0 ? o.page : PAGE;
        return { kind: "page", select: clamp(at + (key === Qt.Key_PageDown ? page : -page), n) };
    }
    if (key === Qt.Key_Home)
        return { kind: "end", select: 0 };
    if (key === Qt.Key_End)
        return { kind: "end", select: n - 1 };
    if (key === Qt.Key_Left || key === Qt.Key_Right) {
        const by = key === Qt.Key_Right ? 1 : -1;
        if (o.row)
            return { kind: "step", by: by, select: wrap(sel, by, n) };
        if (o.column > 0)
            return { kind: "column", select: clamp(at + by * o.column, n) };
    }
    return null;
}
