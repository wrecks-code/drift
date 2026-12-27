.pragma library

// drift · Date: what the widget shows.

// What kit/bar/dates.js writes for the format choice (defaults.js `format`, `customFormat`): a style
// of Dates.STYLES (its shape follows the language of dates), a Qt pattern stored by an older version as it
// is, or the user's own pattern ("short" while it is empty).
function format(preset, custom) {
    if (preset === "custom")
        return custom || "short";
    return preset || "short";
}

// The week the pill shows after a BarDot ("W50").
function week(d) {
    return "W" + isoWeek(d);
}

// ISO 8601 week number (weeks start Monday; week 1 holds the year's first Thursday).
function isoWeek(d) {
    const t = new Date(Date.UTC(d.getFullYear(), d.getMonth(), d.getDate()));
    t.setUTCDate(t.getUTCDate() + 4 - (t.getUTCDay() || 7));
    return Math.ceil(((t - Date.UTC(t.getUTCFullYear(), 0, 1)) / 86400000 + 1) / 7);
}
