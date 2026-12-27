.pragma library

// A span of time, written one way everywhere (docs/STANDARDS.md → Words), beside Units, Clock
// and Dates. Host-free, tested in tests/unit/duration.test.mjs.
//   short(ms)            a pill: "1h31m", "45m", "<1m" (Next Meeting, Work Time)
//   spoken(ms, most, by) everywhere else, the settings pages' form: "1 h 30 min", "2 days 3 h", "1.5 s"
//   ago(ms) / until(ms)  "5 min ago", "just now" / "in 1 h 30 min", "in under 1 min"
//   days(n)              "1 day", "3 days"

// A duration as the bar writes it: "1h31m", "45m", "<1m".
function short(ms) {
    var total = Math.floor(ms / 60000);
    if (total < 1)
        return "<1m";
    var h = Math.floor(total / 60), m = total % 60;
    return (h > 0 ? h + "h" : "") + (m > 0 ? m + "m" : "");
}
// The pill's name of older versions.
var duration = short;

// A duration nudged by `by` ms, kept between 10 s and 24 h.
function nudge(ms, by) {
    return Math.max(10000, Math.min(24 * 3600000, ms + by));
}

function days(n) {
    return n + (Math.abs(n) === 1 ? " day" : " days");
}

// The units, largest first; `by` drops the smaller ones ("min": no seconds).
var UNITS = [[86400, days], [3600, n => n + " h"], [60, n => n + " min"], [1, n => n + " s"]];

// "1 h 30 min 5 s", "2 days 3 h": at most `most` units (all by default), counted from the largest
// that is not 0, down to `by` ("s" or "min"). Less than the smallest unit: "0 s" / "under 1 min".
function spoken(ms, most, by) {
    const smallest = by === "min" ? 60 : 1;
    // Under a minute, a part of a second stays: "1.5 s", as the settings pages name a delay.
    if (smallest === 1 && ms > 0 && ms < 60000 && ms % 1000)
        return Math.round(ms / 100) / 10 + " s";
    let left = Math.floor(Math.max(0, ms) / 1000 / smallest) * smallest;
    if (left === 0)
        return smallest === 1 ? "0 s" : "under 1 min";
    const out = [];
    for (const [size, word] of UNITS) {
        if (size < smallest || (most && out.length >= most))
            break;
        const n = Math.floor(left / size);
        left -= n * size;
        if (n > 0)
            out.push(word(n));
        else if (out.length > 0 && most)
            // A gap ("1 day 0 h") counts as a unit: "1 day" says the span to its precision.
            out.push("");
    }
    return out.filter(x => x).join(" ");
}

// "just now", "5 min ago", "3 h ago", "2 days ago": the largest unit.
function ago(ms) {
    return ms < 60000 ? "just now" : spoken(ms, 1, "min") + " ago";
}

// "in 1 h 30 min", "in 12 min", "in under 1 min".
function until(ms) {
    return "in " + spoken(ms, 2, "min");
}
