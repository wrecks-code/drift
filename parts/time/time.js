.pragma library

// drift · Time: how the widget lays out the time (the text itself comes from kit/bar/clock.js).

// The time cut around its pivot, the part that sits on the screen centre: the middle colon
// (HH:mm, h:mm AP), or with an even number of colons the middle segment (mm in HH:mm:ss,
// the whole text without a colon).
function split(text) {
    const segs = text.split(":"), n = segs.length;
    if (n % 2 === 0)
        return { left: segs.slice(0, n / 2).join(":"), pivot: ":", right: segs.slice(n / 2).join(":") };
    const m = (n - 1) / 2;
    return {
        left: m > 0 ? segs.slice(0, m).join(":") + ":" : "",
        pivot: segs[m],
        right: m < n - 1 ? ":" + segs.slice(m + 1).join(":") : ""
    };
}

// The widest a text can get as the time ticks: every digit replaced by the font's widest one.
function widest(text, digit) {
    return text.replace(/[0-9]/g, digit);
}

// Width of each side of the pivot and of the pivot's own slot. Both sides get the same width,
// so the pivot is the middle whatever the font does with its digits; sized for the widest
// digits so the pill doesn't change width while the time ticks.
function slots(widths) {
    return {
        side: Math.max(widths.left, widths.right, widths.leftWidest, widths.rightWidest),
        pivot: Math.max(widths.pivot, widths.pivotWidest)
    };
}
