.pragma library
.import "../../kit/services/calendar-events.js" as E
.import "../../kit/bar/duration.js" as Dur

// drift · Next Meeting's logic, host-free (tests/unit/nextmeeting.test.mjs). `ev` as drift-calendar
// prints it, with drift · Calendar's rules already applied (cancelled ones and hidden titles left
// out: kit/services/calendar.js).

// The events of the agenda: today and the `days` - 1 after it (from local midnight), whatever
// overlaps them. The feed holds a wider window (drift-calendar --write) for every widget.
function inAgenda(events, nowMs, days) {
    var from = new Date(nowMs);
    from.setHours(0, 0, 0, 0);
    var to = new Date(from);
    to.setDate(to.getDate() + Math.max(1, days));
    return events.filter(function (ev) {
        var s = E.startMs(ev), e = E.endMs(ev);
        return s < to.getTime() && (e > from.getTime() || s >= from.getTime());
    });
}

// How far past midnight the pill still looks: a meeting at 00:10 counts down from 23:10 on.
var AHEAD_MS = 60 * 60000;

// The meeting the pill counts down to: one running for less than `nowWindowMs` (0: none), else the
// next one that starts today, or within AHEAD_MS (a meeting just after midnight). All-day events
// never count. null without one.
function next(events, nowMs, nowWindowMs) {
    var midnight = new Date(nowMs);
    midnight.setHours(24, 0, 0, 0);
    var until = Math.max(midnight.getTime(), nowMs + AHEAD_MS);
    var best = null;
    events.forEach(function (ev) {
        if (ev.allDay)
            return;
        var s = E.startMs(ev), e = E.endMs(ev);
        if (s >= until)
            return;
        var running = nowWindowMs > 0 && s <= nowMs && nowMs < s + Math.min(e - s, nowWindowMs);
        if ((s > nowMs || running) && (best === null || s < E.startMs(best)))
            best = ev;
    });
    return best;
}

// The agenda's events with the pill's meeting added when it is past the agenda's days (after
// midnight with one day shown), so the popout has its row and Join.
function withNext(events, ev) {
    return ev && events.indexOf(ev) < 0 ? events.concat([ev]) : events;
}

// Whether the pill shows the title. `display` is the bar's mode, `hovered` what the slot's
// `expanded` says (the pointer rests on the pill, popout closed), `popoutOpen` whether the agenda is
// open. `ev` is the meeting `next` returned: it is upcoming or still "now", so "near" is the last
// `leadMin` minutes before its start and the running time after (0: never by itself). Compact never
// shows it, full always does; in hover mode an open popout folds it, near or not (the agenda shows it).
function showTitle(display, hovered, ev, nowMs, leadMin, popoutOpen) {
    if (!ev || display === "compact")
        return false;
    if (display !== "hover")
        return true;
    if (popoutOpen)
        return false;
    return hovered || (leadMin > 0 && E.startMs(ev) - nowMs <= leadMin * 60000);
}

// "Now" once it began, else the time left ("1h31m", "<1m").
function countdown(ev, nowMs) {
    var left = E.startMs(ev) - nowMs;
    return left <= 0 ? "Now" : Dur.short(left);
}

// A meeting link that is a plain http(s) URL, "" otherwise.
function link(ev) {
    return plainUrl(ev && ev.meetingUrl);
}

function plainUrl(text) {
    var url = String(text || "").trim();
    return /^https?:\/\/[^\s/]+(?:[/?#][^\s]*)?$/i.test(url) ? url : "";
}

// What a click on an event's row opens: its own link (the feed's URL property, plain http(s)), else
// the calendar's day view from `dayLink` with {date} replaced by the event's local day,
// else "" (the row is not clickable). `dayLink` must itself be an http(s) link.
function eventLink(ev, dayLink) {
    var own = plainUrl(ev && ev.url);
    if (own !== "")
        return own;
    var template = String(dayLink || "").trim();
    if (!ev || template === "" || template.indexOf("{date}") < 0)
        return "";
    var d = E.date(ev.start, ev.allDay);
    var pad = function (n) { return (n < 10 ? "0" : "") + n; };
    return plainUrl(template.split("{date}").join(d.getFullYear() + "-" + pad(d.getMonth() + 1) + "-" + pad(d.getDate())));
}

// "past", "now" or "upcoming".
function phase(ev, nowMs) {
    if (nowMs >= E.endMs(ev))
        return "past";
    return nowMs >= E.startMs(ev) ? "now" : "upcoming";
}

// How much of a running meeting is left, 0..1; 0 before and after it.
function left(ev, nowMs) {
    const start = E.startMs(ev), end = E.endMs(ev);
    return end > start && nowMs >= start && nowMs < end ? (end - nowMs) / (end - start) : 0;
}

// The popout's rows: a heading per day ({ kind: "day", day: Date, when: "today" | "tomorrow" | "" }),
// then one quiet row for the day's all-day events ({ kind: "allDay", titles: [string] }), then its
// timed meetings ({ kind: "event", ev }), by start.
function agenda(events, nowMs) {
    var today = new Date(nowMs);
    today.setHours(0, 0, 0, 0);
    var tomorrow = new Date(today.getTime() + 86400000);
    var days = [], byKey = {};
    events.slice().sort(function (a, b) { return E.startMs(a) - E.startMs(b); }).forEach(function (ev) {
        var d = E.date(ev.start, ev.allDay);
        var key = d.toDateString();
        if (!byKey[key]) {
            byKey[key] = { day: d, when: key === today.toDateString() ? "today" : key === tomorrow.toDateString() ? "tomorrow" : "", allDay: [], timed: [] };
            days.push(byKey[key]);
        }
        if (ev.allDay)
            byKey[key].allDay.push(String(ev.summary || "(no title)"));
        else
            byKey[key].timed.push(ev);
    });
    var rows = [];
    days.forEach(function (d) {
        rows.push({ kind: "day", day: d.day, when: d.when });
        if (d.allDay.length > 0)
            rows.push({ kind: "allDay", titles: d.allDay });
        d.timed.forEach(function (ev) { rows.push({ kind: "event", ev: ev }); });
    });
    return rows;
}

// Reminders: the meetings that start within `minutes` from now (all-day ones never), each
// once; `remindKey` names it for the marker that keeps it to one notification, however many bars.
function due(events, nowMs, minutes) {
    if (!(minutes > 0))
        return [];
    return events.filter(function (ev) {
        if (ev.allDay)
            return false;
        var s = E.startMs(ev);
        return s > nowMs && s - nowMs <= minutes * 60000;
    });
}

function remindKey(ev) {
    return (String(ev.uid || ev.summary || "meeting") + "@" + ev.start).replace(/[^A-Za-z0-9._@-]/g, "_").slice(0, 200);
}

// The reminder's text: when, and where if a room is known.
function reminder(ev, nowMs) {
    var left = Math.max(1, Math.round((E.startMs(ev) - nowMs) / 60000));
    return {
        summary: ev.summary || "Meeting",
        body: "Starts in " + left + (left === 1 ? " minute" : " minutes") + (ev.location && !link(ev) ? " · " + ev.location : ""),
        join: link(ev)
    };
}
