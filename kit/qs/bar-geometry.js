.pragma library
.import "monitors.js" as Mon

// Where the Drift bar sits, for the bar (surfaces/bar/bar/BarLook.qml) and for what lines up with
// it (the notification popups, surfaces/notifications/Config.qml). Settings → Bar → Size gives the
// strip's height; drift · Windows → Gaps (parts/hypr, Hyprland's gaps_out) the outer gap, where
// windows start below the bar and from the screen's edges.

// Per size: the strip, the pills in it, and the factor for the bar's text and icon sizes.
var SIZES = {
    small: { thickness: 38, pillHeight: 26, scale: 0.85 },
    normal: { thickness: 44, pillHeight: 30, scale: 1 },
    large: { thickness: 52, pillHeight: 36, scale: 1.2 }
};

// The strip's own distance to the screen's edges.
var EDGE = 12;

// The measures of a size by its name ("small", "normal", "large"); anything else is Normal.
function size(name) {
    return SIZES[name] ?? SIZES.normal;
}

// Hyprland's gaps_out from drift · Windows' settings (`gapsOut`, 0-200 as parts/hypr/apply.py
// writes it); 12, Hyprland's default there, when it is not a number.
function outerGap(hyprConf) {
    const v = hyprConf?.gapsOut;
    const n = Number(v);
    if (v === undefined || v === null || String(v).trim() === "" || isNaN(n))
        return 12;
    return Math.round(Math.max(0, Math.min(200, n)));
}

// Where windows start under the bar, and the bar's popouts with them: below the strip (its edge
// above it, the exclusive zone one pixel less) plus the outer gap.
function popoutTop(sizeName, gap) {
    return EDGE + size(sizeName).thickness + gap - 1;
}

// Whether the bar stands on the screen `screenName` by its "Show on" (`value`), as
// surfaces/bar/bar/Outputs.qml picks it: `monitors` is Hyprland's list (null until read; then
// "All monitors" means every screen and a list none), an empty list means every screen.
function barOn(value, monitors, focused, screenName) {
    if (monitors === null || monitors === undefined)
        return Mon.mode(value) === "all";
    if (monitors.length === 0)
        return true;
    return Mon.showOn(value, monitors, focused).includes(screenName);
}

// The top of what lines up with the bar's popouts on a screen: under the bar where it stands,
// else the outer gap from the screen's top edge (where windows start there).
function topOn(barHere, sizeName, gap) {
    return barHere ? popoutTop(sizeName, gap) : gap;
}
