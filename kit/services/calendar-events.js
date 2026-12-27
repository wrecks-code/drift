.pragma library

// Calendar events as drift-calendar (next to this file) prints them ({"events": [...]}: allDay, start,
// end, summary, location, meetingUrl, url (the event's own URL property, "" without), uid, status; an
// all-day event is UTC midnight of its calendar day), for the bar widgets that list them (Next Meeting,
// All-Day Events). Host-free, tested in tests/unit/events.test.mjs.

// The events of drift-calendar's output; [] for anything unreadable.
function parse(text) {
    try {
        var j = JSON.parse(text);
        return Array.isArray(j && j.events) ? j.events : [];
    } catch (e) {
        return [];
    }
}

// An all-day event's day at local midnight (it comes as UTC midnight), others as they are.
function date(iso, allDay) {
    var d = new Date(iso);
    return allDay === true ? new Date(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate()) : d;
}

function startMs(ev) {
    return date(ev.start, ev.allDay).getTime();
}

function endMs(ev) {
    return date(ev.end || ev.start, ev.allDay).getTime();
}

// Cancelled in the feed, or its title starts with one of `prefixes` ("Canceled", …) and a colon.
function cancelled(ev, prefixes) {
    if (ev.status === "cancelled")
        return true;
    var title = String(ev.summary ?? "").toLowerCase();
    return prefixes.some(function (p) { return title.indexOf(p.toLowerCase() + ":") === 0; });
}
