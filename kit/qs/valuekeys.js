.pragma library

// One key table for a control that picks a value on a line (STANDARDS → Behaviour): the
// segments of a settings page and the sliders of a settings page and of a popout. A control maps
// the answer to its own value; this says what the key means.
//
// segment(key, from, n): the segment a key goes to from `from` of `n`, or -1 for a key that is none.
//   Left and Right step and stop at the ends, Home and End go to the first and the last.
// slider(key, value, minimum, maximum, by, vertical): the value a key goes to, or NaN. Right and
//   Left step by `by`; Up and Down too where `vertical` (a slider takes them while it has the
//   focus); Home and End go to the ends. The caller keeps the result inside its range.

function segment(key, from, n) {
    if (n <= 0)
        return -1;
    if (key === Qt.Key_Left)
        return Math.max(0, from - 1);
    if (key === Qt.Key_Right)
        return Math.min(n - 1, from + 1);
    if (key === Qt.Key_Home)
        return 0;
    if (key === Qt.Key_End)
        return n - 1;
    return -1;
}

function slider(key, value, minimum, maximum, by, vertical) {
    if (key === Qt.Key_Right || (vertical && key === Qt.Key_Up))
        return value + by;
    if (key === Qt.Key_Left || (vertical && key === Qt.Key_Down))
        return value - by;
    if (key === Qt.Key_Home)
        return minimum;
    if (key === Qt.Key_End)
        return maximum;
    return NaN;
}
