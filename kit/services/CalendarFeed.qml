pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "../qs"
import "../qs/settings.js" as DS
import "calendar.js" as C
import "calendar-defaults.js" as D

// The calendar feed Next Meeting and All-Day Events read: one per bar process, however many bars
// and widgets. Once per drift · Calendar's "Fetch every" it runs `drift-calendar --write`, which
// downloads the feed and parses it once into ~/.cache/drift/calendar/events.json; the widgets only
// filter `events`. `error` says why the last fetch failed ("" when it did not), `fetched` since
// when the copy in use is there (ISO, "" without one).
Singleton {
    id: feed

    readonly property var conf: DS.read(DriftSettings.store("driftCalendar"), D.defaults)
    readonly property string program: Paths.tool("drift-calendar")
    readonly property string path: Paths.cache + "/calendar/events.json"

    property var events: []
    property string error: ""
    property string fetched: ""
    readonly property bool fetching: run.running

    // A refresh while one runs comes after it.
    property bool again: false

    // Download the feed now (the refresh in a popout); the file is read when drift-calendar exits.
    function refetch() {
        start(true);
    }

    function start(fresh) {
        if (run.running) {
            again = again || fresh;
            return;
        }
        run.fresh = fresh;
        run.running = true;
    }

    function take(text) {
        const f = C.feedFile(text);
        events = f.events;
        error = f.error;
        fetched = f.fetched;
    }

    Process {
        id: run
        property bool fresh: false
        command: [feed.program, "--write"].concat(fresh ? ["--no-cache"] : [])
        onExited: {
            file.reload();
            if (feed.again) {
                feed.again = false;
                feed.start(true);
            }
        }
    }

    LiveFile {
        id: file
        path: feed.path
        onRead: text => feed.take(text)
    }

    // The feeds changed (the Calendar page writes ~/.config/drift/calendar-url): fetch them
    // now. The first read is the bar starting, which the run below covers.
    property bool feedsSeen: false
    LiveFile {
        path: Paths.config + "/calendar-url"
        onRead: {
            if (feed.feedsSeen)
                feed.start(true);
            feed.feedsSeen = true;
        }
        // No file yet: the first one written is a change.
        onGone: feed.feedsSeen = true
    }

    // The first run uses a copy still fresh (a restart of the bar parses nothing); then one
    // download per "Fetch every".
    Component.onCompleted: start(false)
    Timer {
        // One of the offered intervals (parts/calendar/part.json `settings`).
        interval: Parts.option("driftCalendar", "refreshMinutes", feed.conf.refreshMinutes, D.defaults.refreshMinutes) * 60000
        running: true
        repeat: true
        onTriggered: feed.start(true)
    }
}
