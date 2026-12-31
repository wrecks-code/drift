.pragma library

// drift · Keyboard & Mouse's "Wrap around at the outer edges", free of QML for
// tests/unit/wrap.test.mjs. A screen is { name, x, y, width, height } in the layout's pixels.

// The pointer lands this far inside, clear of the strip on that edge, which would send it back.
var INSET = 3;

function right(s) {
    return s.x + s.width;
}

// The screens on the layout's outer edge on `side` ("left" or "right"): more than one when stacked.
function outer(screens, side) {
    const edge = side === "left" ? Math.min(...screens.map(s => s.x)) : Math.max(...screens.map(right));
    return screens.filter(s => (side === "left" ? s.x : right(s)) === edge);
}

// Whether `name` gets a strip on `side`. None with monitors only above each other: the pointer
// would wrap on one and the same screen.
function hasEdge(screens, name, side) {
    const left = outer(screens, "left");
    const wraps = !outer(screens, "right").some(s => left.includes(s));
    return wraps && outer(screens, side).some(s => s.name === name);
}

// Where the pointer goes that left on `side` at height `y`: the same height on the other edge, or
// the nearest one a screen there has.
function target(screens, side, y) {
    const other = side === "left" ? "right" : "left";
    const spots = outer(screens, other).map(s => ({
        x: other === "left" ? s.x + INSET : right(s) - 1 - INSET,
        y: Math.max(s.y, Math.min(s.y + s.height - 1, Math.round(y)))
    }));
    return spots.reduce((a, b) => Math.abs(b.y - y) < Math.abs(a.y - y) ? b : a);
}
