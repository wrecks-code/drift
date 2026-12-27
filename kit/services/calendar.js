.pragma library
.import "calendar-events.js" as E
.import "../qs/settings.js" as DS

// drift · Calendar's logic, host-free (tests/unit/calendarfeed.test.mjs): the shared settings
// applied to drift-calendar's events before a widget looks at them.

// What the settings say, ready to use: { prefixes, hidden, strip (a RegExp or null) }. A pattern
// that does not compile removes nothing.
function rules(conf) {
    var strip = null;
    try {
        strip = conf.stripPattern ? new RegExp(conf.stripPattern) : null;
    } catch (e) {
        strip = null;
    }
    return { prefixes: DS.list(conf.cancelledPrefixes), hidden: DS.list(conf.hideTitles), strip: strip };
}

// The events as the widgets show them: cancelled ones (Events.cancelled, on the title as the feed
// has it) left out, the strip pattern removed from each title, then hidden titles (the whole title,
// after the strip) left out. Copies; the input stays as it is.
function clean(events, r) {
    var out = [];
    events.forEach(function (ev) {
        if (E.cancelled(ev, r.prefixes))
            return;
        var title = String(ev.summary ?? "");
        if (r.strip)
            title = title.replace(r.strip, "");
        title = title.trim();
        if (r.hidden.indexOf(title) >= 0)
            return;
        out.push(Object.assign({}, ev, { summary: title }));
    });
    return out;
}

// drift-calendar's events.json (`drift-calendar --write`): { events, error (why the last fetch
// failed, "" if it did not), fetched (when the copy in use was downloaded, ISO, "" without one) }.
// Anything unreadable is no events and no error: the file is only being written.
function feedFile(text) {
    try {
        var j = JSON.parse(text);
        return {
            events: Array.isArray(j && j.events) ? j.events : [],
            error: String(j.error ?? ""),
            fetched: String(j.fetched ?? "")
        };
    } catch (e) {
        return { events: [], error: "", fetched: "" };
    }
}
