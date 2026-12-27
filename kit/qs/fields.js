.pragma library

// What a settings text field accepts: each check gives "" for a value it takes, else the
// one line the field shows under it (red). Nothing it refuses is stored: the old value stays.
// Used by the kit rows DriftNumberRow, DriftTimeRow and DriftText's `check`; tests/unit/fields.test.mjs.

// A number from `min` to `max` with at most `decimals` places; "" passes when `empty` (unset).
function number(text, o) {
    o = o || {};
    var t = String(text === undefined || text === null ? "" : text).trim();
    if (t === "")
        return o.empty === false ? "Enter a number" : "";
    var places = o.decimals === undefined ? 6 : o.decimals;
    var re = places > 0 ? new RegExp("^-?\\d+(\\.\\d{1," + places + "})?$") : /^-?\d+$/;
    if (!re.test(t))
        return places > 0 ? "A number, like " + example(o) : "A whole number, like " + example(o);
    var n = parseFloat(t);
    if ((o.min !== undefined && n < o.min) || (o.max !== undefined && n > o.max))
        return "From " + o.min + " to " + o.max;
    return "";
}
function example(o) {
    var lo = o.min === undefined ? 0 : o.min, hi = o.max === undefined ? 100 : o.max;
    return String(lo <= 0 && hi >= 0 ? (o.decimals > 0 ? "12.5" : "12") : lo);
}

// A time of day, "HH:MM" on the 24-hour clock.
function timeOfDay(text) {
    var m = /^(\d{1,2}):(\d{2})$/.exec(String(text || "").trim());
    if (!m || Number(m[1]) > 23 || Number(m[2]) > 59)
        return "A time from 00:00 to 23:59, like 06:00";
    return "";
}
// "6:5" → 365 minutes after midnight; -1 for no time.
function minutes(text) {
    var m = /^(\d{1,2}):(\d{2})$/.exec(String(text || "").trim());
    return m ? Number(m[1]) * 60 + Number(m[2]) : -1;
}
// 365 → "06:05" (round the day).
function hhmm(min) {
    min = ((Math.round(min) % 1440) + 1440) % 1440;
    var pad = function (n) { return (n < 10 ? "0" : "") + n; };
    return pad(Math.floor(min / 60)) + ":" + pad(min % 60);
}
// The keys of a time of day (Night Light's handles, DriftTimeRow): Up/Right 15 minutes later,
// Down/Left earlier, Page Up/Down an hour; 0 for any other key.
function timeStep(key) {
    var steps = {};
    steps[Qt.Key_Left] = -15;
    steps[Qt.Key_Down] = -15;
    steps[Qt.Key_Right] = 15;
    steps[Qt.Key_Up] = 15;
    steps[Qt.Key_PageDown] = -60;
    steps[Qt.Key_PageUp] = 60;
    return steps[key] || 0;
}
// The time `step` minutes on from `text`, on the 15-minute grid.
function stepTime(text, step) {
    var m = minutes(text);
    return hhmm(Math.round(((m < 0 ? 0 : m) + step) / 15) * 15);
}

// Text that must hold each of `parts` ("%s" in a search address, "{date}" in a file name).
function contains(text, parts) {
    var t = String(text || "");
    var missing = (parts || []).filter(function (p) { return t.indexOf(p) < 0; });
    return t.trim() === "" || missing.length === 0 ? "" : "Needs " + missing.join(" and ");
}

// A regular expression (JavaScript's, as the code reads it); "" passes.
function regex(text) {
    try {
        new RegExp(String(text || ""));
        return "";
    } catch (e) {
        return "Not a valid pattern: " + String(e.message || e).replace(/^Invalid regular expression: /, "");
    }
}
