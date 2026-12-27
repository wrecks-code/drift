import QtQuick
import Quickshell
import Quickshell.Io
import "../qs"
import "calendar.js" as C
import "../bar/clock.js" as Clock
import "../bar/dates.js" as Dates

// What the settings pages say about the calendar feed: the state of drift-calendar's file,
// which the bar writes (CalendarFeed) and this only reads. `line` for the Calendar page, `problem`
// true while the widgets show nothing new (no feed, a failed fetch).
QtObject {
    id: state

    readonly property string path: Paths.cache + "/calendar/events.json"
    property var feed: ({ events: [], error: "", fetched: "" })
    property bool read: false
    property real now: Date.now()

    readonly property bool problem: read && feed.error !== ""
    readonly property string line: {
        if (!read)
            return "Not fetched yet: the bar fetches the feed while Next Meeting or All-Day Events is in it.";
        if (feed.error !== "")
            return feed.fetched !== "" ? "Couldn't fetch the feed (" + feed.error + "). The widgets show the copy from " + age(feed.fetched) + "." : "No feed: " + feed.error + ".";
        return "Fetched " + age(feed.fetched) + "; " + feed.events.length + (feed.events.length === 1 ? " event" : " events") + " in it.";
    }

    function age(iso) {
        const d = new Date(iso);
        const look = Ui.barLook;
        return d.toDateString() === new Date(now).toDateString() ? "at " + Clock.time(d, look) : "on " + Dates.text(d, "day", look) + " at " + Clock.time(d, look);
    }

    readonly property LiveFile file: LiveFile {
        path: state.path
        onRead: text => {
            state.feed = C.feedFile(text);
            state.read = true;
            state.now = Date.now();
        }
        onGone: state.read = false
    }
}
