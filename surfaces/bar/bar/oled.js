.pragma library

// Burn-in protection for OLED monitors, as pure functions (tests/unit/oled.test.mjs); the
// bar's BarGuard.qml uses them. Settings → Bar → Burn-in protection.

var MAX_SHIFT = 4;

// Pixel shift: where the bar's content is at step `step` (a whole number, counting up from 0) for
// a shift of `amount` px: one pixel at a time around the edge of the square from -amount to
// +amount, so it never jumps, and every position has its mirror image: on average the bar, and
// the clock on the exact screen centre, stay where they are. { x, y } in px.
function shiftAt(step, amount) {
    var a = Math.max(0, Math.min(MAX_SHIFT, Math.round(Number(amount) || 0)));
    if (a === 0)
        return { x: 0, y: 0 };
    var side = 2 * a;
    var n = 4 * side;
    var i = ((Math.floor(Number(step) || 0) % n) + n) % n;
    var edge = Math.floor(i / side);
    var t = i % side;
    if (edge === 0)
        return { x: -a + t, y: -a };
    if (edge === 1)
        return { x: a, y: -a + t };
    if (edge === 2)
        return { x: a - t, y: a };
    return { x: -a, y: a - t };
}

// The number of steps before the path starts again.
function cycle(amount) {
    var a = Math.max(0, Math.min(MAX_SHIFT, Math.round(Number(amount) || 0)));
    return 8 * a;
}

// A whole number of minutes from a stored value, at least `min`, else `fallback`.
function minutes(value, min, fallback) {
    var n = Number(value);
    return isFinite(n) && n >= min ? Math.round(n) : fallback;
}
