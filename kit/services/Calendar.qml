import QtQuick
import Quickshell
import Quickshell.Io
import "../qs"
import "../qs/settings.js" as DS
import "calendar.js" as C
import "calendar-defaults.js" as D

// drift · Calendar's settings as Next Meeting and All-Day Events use them: one per widget, read
// from the driftCalendar store (the page in System → Calendar).
QtObject {
    id: cal

    // The stored values; a test may set them directly.
    property var stored: DriftSettings.store("driftCalendar")
    readonly property var conf: DS.read(stored, D.defaults)
    readonly property var rules: C.rules(conf)
    // A command line typed on the Calendar page (a web calendar) goes before the calendar app.
    readonly property string command: String(conf.calendarCommand).trim()
    // The calendar app of Settings → Default Apps (drift-default-apps calendar); "" for none.
    property string appId: ""
    readonly property bool hasApp: command !== "" || appId !== ""
    // The link to a day in the web calendar, with {date} for the day (Next Meeting: M.eventLink).
    readonly property string dayLink: conf.dayLink

    // drift-calendar's events with the shared rules applied (calendar.js).
    function clean(events) {
        return C.clean(events, rules);
    }

    // What the Calendar button starts, for the widget's bar.launch (the popout closes first): the
    // command line, else the app's desktop id (Launch.app starts it); null without either.
    readonly property var appCommand: command !== "" ? ["sh", "-c", command] : appId !== "" ? appId : null

    // Asks which app that is: once at the start and each time a popout with the button opens, so
    // an app installed or chosen meanwhile is there.
    readonly property string tool: Paths.tool("drift-default-apps")
    function lookUp() {
        if (!lookup.running)
            lookup.running = true;
    }
    readonly property Process lookup: Process {
        command: [cal.tool, "calendar"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: cal.appId = text.trim()
        }
    }
}
