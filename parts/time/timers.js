.pragma library
.import "../../kit/bar/clock.js" as Clock
.import "../../kit/bar/duration.js" as Dur

// The Time popout's timer and alarm, as numbers (Timers.qml keeps the state).

// 754000 -> "12:34", 3754000 -> "1:02:34"; a running timer rounds up, so it reads 0:01 until it ends.
function clock(ms, up) {
    const total = Math.max(0, up ? Math.ceil(ms / 1000) : Math.floor(ms / 1000));
    const h = Math.floor(total / 3600);
    const m = Math.floor(total / 60) % 60;
    const s = total % 60;
    const pad = n => (n < 10 ? "0" : "") + n;
    return h > 0 ? h + ":" + pad(m) + ":" + pad(s) : pad(m) + ":" + pad(s);
}

// What is left of a timer: running from `endsAt`, paused at `leftMs`.
function remaining(t, now) {
    if (t.state === "running")
        return Math.max(0, t.endsAt - now);
    if (t.state === "paused")
        return t.leftMs;
    return t.durationMs;
}

// A duration nudged by `by` ms, kept between 10 s and 24 h.
function nudge(ms, by) {
    return Math.max(10000, Math.min(24 * 3600000, ms + by));
}

// "5 min", "1 h 30 min", "45 s": how a preset or a set duration is named (kit/bar/duration.js).
function spoken(ms) {
    return Dur.spoken(Math.round(ms / 1000) * 1000);
}

// An alarm time is minutes after midnight. The wheel turns the hour or the minute on its own.
function turn(at, hours, by) {
    const h = Math.floor(at / 60);
    const m = at % 60;
    return hours ? ((h + by + 24) % 24) * 60 + m : h * 60 + (m + by + 60) % 60;
}

// 450 -> "07:30" (or "7:30 AM": the time format in `look`, kit/bar/clock.js)
function hhmm(at, look) {
    return Clock.time(new Date(2000, 0, 15, Math.floor(at / 60), at % 60), look);
}

// The next time the clock shows `at`, as ms since the epoch.
function nextAt(at, now) {
    const d = new Date(now);
    d.setHours(Math.floor(at / 60), at % 60, 0, 0);
    if (d.getTime() <= now) {
        d.setDate(d.getDate() + 1);
        d.setHours(Math.floor(at / 60), at % 60, 0, 0);
    }
    return d.getTime();
}

// An alarm that is due still rings this long after its time (bar restart, suspend).
function stale(due, now) {
    return now - due > 10 * 60000;
}

// A typed duration: "25" minutes, "1:30" a minute and a half (as the timer shows it),
// "1:02:30" with hours. NaN for anything else; kept between 10 s and 24 h like the wheel.
function parseDuration(text) {
    var t = String(text).trim();
    if (!/^\d{1,4}(:\d{1,2}){0,2}$/.test(t))
        return NaN;
    var p = t.split(":").map(function (x) { return parseInt(x, 10); });
    var ms;
    if (p.length === 1)
        ms = p[0] * 60000;
    else if (p.length === 2)
        ms = p[1] > 59 ? NaN : (p[0] * 60 + p[1]) * 1000;
    else
        ms = p[1] > 59 || p[2] > 59 ? NaN : (p[0] * 3600 + p[1] * 60 + p[2]) * 1000;
    return isNaN(ms) || ms <= 0 ? NaN : nudge(ms, 0);
}

// A typed time of day as minutes after midnight: "7:15", "19:30", "715", "7" (the hour),
// with AM or PM after it in the locale's words or as "a"/"p" ("7:15 pm"), whatever the time format
// shows. Without AM/PM the hour is as on a 24 h clock. NaN for anything else.
function parseTime(text, look) {
    var t = String(text).trim().toLowerCase();
    var loc = look ? look.locale : null;
    var am = [String((loc && loc.amText) || "am").toLowerCase(), "am", "a"];
    var pm = [String((loc && loc.pmText) || "pm").toLowerCase(), "pm", "p"];
    var half = "";
    var words = [[am, "am"], [pm, "pm"]];
    for (var i = 0; i < words.length && !half; i++)
        for (var j = 0; j < words[i][0].length; j++) {
            var w = words[i][0][j].replace(/\./g, "");
            var bare = t.replace(/\./g, "");
            if (w && bare.length > w.length && bare.slice(-w.length) === w) {
                half = words[i][1];
                t = bare.slice(0, -w.length).trim();
                break;
            }
        }
    var m = /^(\d{1,2})(?::?(\d{2}))?$/.exec(t);
    if (!m)
        return NaN;
    var h = parseInt(m[1], 10), min = m[2] ? parseInt(m[2], 10) : 0;
    if (min > 59)
        return NaN;
    if (half) {
        if (h < 1 || h > 12)
            return NaN;
        h = h % 12 + (half === "pm" ? 12 : 0);
    } else if (h > 23) {
        return NaN;
    }
    return h * 60 + min;
}
