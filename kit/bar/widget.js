.pragma library

// The base settings every bar widget has (docs/WIDGETS.md, "The contract"). The slot merges them
// under a widget's own defaults.js, so `conf.display` always exists; the settings app shows the row
// for them ("Behaviour", kit/DriftDisplayCard.qml) on the page of a part with `"display": true`.
//   display: "full"    the whole pill, always
//            "compact" only the short form; BarDetail stays folded, the popout shows the rest
//            "hover"   the short form at rest, the whole pill while the pointer rests on it, but
//                      always the short form while its popout is open (the popout shows the rest)
var defaults = {
    display: "full"
};

var modes = [
    { label: "Full", value: "full" },
    { label: "Compact", value: "compact" },
    { label: "Expand on hover", value: "hover" }
];

// How long the pointer rests on a pill before it opens in "hover" mode, and how long it stays
// open after the pointer left: a sweep across the bar opens nothing, a short slip closes nothing.
var hoverOpenMs = 250;
var hoverHoldMs = 400;
// How long a tap on a folded pill keeps it unfolded (a touchscreen has no hover to leave).
var tapHoldMs = 4000;

// A widget's defaults with the base ones under them (its own value wins).
function withBase(own) {
    return Object.assign({}, defaults, own || {});
}

// Whether the pill shows its full form: `hovered` is the pointer after hoverOpenMs / hoverHoldMs.
// An open popout folds a "hover" pill, even with the pointer on it.
function expanded(display, hovered, popoutOpen) {
    if (display === "compact")
        return false;
    if (display === "hover")
        return hovered && !popoutOpen;
    return true;
}

// A widget's settings as the bar hands them in: while a narrow bar folds it (docs/WIDGETS.md,
// "Narrow bars") it shows as if set to Compact, whatever its own `display` says.
function folded(conf, fold) {
    return fold ? Object.assign({}, conf, { display: "compact" }) : conf;
}
