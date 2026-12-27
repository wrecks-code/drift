.pragma library

// The one way Drift writes a time of day. Every place that shows one (the bar's clock, the
// popouts, the notification list, the lock screen) goes through here, so the format picked in
// Settings → Region & Location → Time format reaches all of them. Host-free: tests/unit/clock.test.mjs.
//
//   look   anything with `timeFormat` (a value of CHOICES; anything else is 24 h) and `locale` (its
//          AM/PM text; none: "AM"/"PM"): a bar widget's `look`, `Ui.barLook` on a settings page,
//          `DriftSettings.timeLook` everywhere else.
//   date   a Date, ms since the epoch or an ISO text.
//
//   time(date, look)          "14:05", "2:05 PM", "2:05"; `seconds` true adds them ("14:05:09").
//   range(from, to, look)     "09:00–10:30", "9:00–10:30 AM", "11:30 AM–1:00 PM"; no `to`: time(from).

// The stored values are Qt format texts (what the Time widget stored before).
var CHOICES = [
    { value: "HH:mm", label: "24 h" },
    { value: "H:mm", label: "24 h, no leading zero" },
    { value: "h:mm AP", label: "12 h" },
    { value: "h:mm", label: "12 h, no AM/PM" }
];

function format(look) {
    var f = look ? look.timeFormat : "";
    for (var i = 0; i < CHOICES.length; i++)
        if (CHOICES[i].value === f)
            return f;
    return CHOICES[0].value;
}

function _date(date) {
    return typeof date === "number" || typeof date === "string" ? new Date(date) : date;
}

function _pad(n) {
    return (n < 10 ? "0" : "") + n;
}

// The digits alone, without AM/PM.
function _digits(d, f, seconds) {
    var h = d.getHours();
    var hour = f.charAt(0) === "h" ? h % 12 || 12 : h;
    var text = (f.indexOf("HH") === 0 ? _pad(hour) : String(hour)) + ":" + _pad(d.getMinutes());
    return seconds ? text + ":" + _pad(d.getSeconds()) : text;
}

// "AM" or "PM" in the locale's words, upper case like Qt's "AP".
function _half(d, look) {
    var loc = look ? look.locale : null;
    var pm = d.getHours() >= 12;
    var t = loc ? (pm ? loc.pmText : loc.amText) : "";
    return String(t || (pm ? "PM" : "AM")).toUpperCase();
}

function time(date, look, seconds) {
    var d = _date(date), f = format(look);
    var text = _digits(d, f, seconds === true);
    return f === "h:mm AP" ? text + " " + _half(d, look) : text;
}

function range(from, to, look) {
    if (to === undefined || to === null || to === "")
        return time(from, look);
    var a = _date(from), b = _date(to), f = format(look);
    if (f === "h:mm AP" && _half(a, look) === _half(b, look))
        return _digits(a, f, false) + "–" + time(b, look);
    return time(a, look) + "–" + time(b, look);
}
