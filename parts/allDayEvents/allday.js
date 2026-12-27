.pragma library

// drift · All-Day Events' logic, host-free (tests/unit/alldayevents.test.mjs).

// Today's all-day events ("2026-12-08") as { title, from, to }: one that runs over several days
// counts from its start up to the day before its end (`from` and `to` are its first and last day,
// "" for a one-day event); the same title once, sorted by title. `events` come with drift ·
// Calendar's rules already applied (kit/services/calendar.js: cancelled and hidden ones left out,
// titles stripped).
function entries(events, today) {
    var out = [], seen = {};
    events.forEach(function (ev) {
        if (ev.allDay !== true)
            return;
        var start = String(ev.start ?? "").slice(0, 10), end = String(ev.end || ev.start || "").slice(0, 10);
        if (!(start === today || (start <= today && end > today)))
            return;
        var t = String(ev.summary ?? "").trim();
        if (t === "" || seen[t])
            return;
        seen[t] = true;
        var last = lastDay(end);
        out.push({ title: t, from: last > start ? start : "", to: last > start ? last : "" });
    });
    return out.sort(function (a, b) { return a.title < b.title ? -1 : a.title > b.title ? 1 : 0; });
}

// The day before an end date ("2026-12-10" -> "2026-12-09"); all-day events end on the day after.
function lastDay(end) {
    var d = new Date(end + "T00:00:00Z");
    d.setUTCDate(d.getUTCDate() - 1);
    return d.toISOString().slice(0, 10);
}

// The titles alone.
function titles(events, today) {
    return entries(events, today).map(function (e) { return e.title; });
}

// The short form of a title: the part before the first ":" ("Holiday: Anna" ->
// "Holiday"); without one, or with nothing before it, the first `maxChars` characters, cut at a
// space where there is one. `tail` is the rest, so head + tail is the title again; `cut` says the
// head was cut (the bar adds …).
function shortForm(title, maxChars) {
    var t = String(title ?? "");
    var i = t.indexOf(":");
    if (i > 0 && t.slice(0, i).trim() !== "") {
        var head = t.slice(0, i).trim();
        return { head: head, tail: t.slice(head.length), cut: false };
    }
    if (t.length <= maxChars)
        return { head: t, tail: "", cut: false };
    var n = t.lastIndexOf(" ", maxChars);
    if (n < Math.floor(maxChars / 2))
        n = maxChars;
    return { head: t.slice(0, n), tail: t.slice(n), cut: true };
}
