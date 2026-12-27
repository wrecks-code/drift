import QtQuick
import "../bar/clock.js" as Clock
import "../bar/dates.js" as Dates

// One line in a popout for a data source that failed or is old: why, and how old the copy
// is that the widget shows. Hidden while the source is fine. The calendar widgets (CalendarFeedProblem, kit/services) and
// Weather & Moon use it.
//   SourceProblem { look: root.look; what: "the weather"; error: Weather.lastError; fetched: Weather.fetchedAt; oldAfter: 3600000 }
// `fetched`: when the copy in use was fetched (ms, an ISO text; 0 or "" without one). `oldAfter`: with
// no error, a copy older than this (ms) says so too (0: never).
Row {
    id: problem

    required property var look
    property string what: "the data"
    property string error: ""
    property var fetched: 0
    property real oldAfter: 0
    // The moment the age is measured from; tests set it.
    property real now: Date.now()

    readonly property real fetchedMs: typeof fetched === "number" ? fetched : (fetched ? new Date(fetched).getTime() || 0 : 0)
    readonly property bool old: error === "" && oldAfter > 0 && fetchedMs > 0 && now - fetchedMs > oldAfter
    readonly property string text: {
        if (error !== "")
            return fetchedMs > 0 ? "Couldn't fetch " + what + " (" + error + "). Showing the copy from " + age(fetchedMs) + "." : "Couldn't get " + what + ": " + error + ".";
        return old ? "Not updated since " + age(fetchedMs) + "." : "";
    }

    // "14:05" today, "11 Dec 14:05" before.
    function age(ms) {
        const d = new Date(ms);
        return d.toDateString() === new Date(now).toDateString() ? Clock.time(d, look) : Dates.text(d, "day", look) + " " + Clock.time(d, look);
    }

    visible: text !== ""
    width: parent ? parent.width : Sizes.popoutNarrow
    spacing: Sizes.spaceSM

    MaterialIcon {
        id: icon
        name: problem.error !== "" ? "sync_problem" : "history"
        size: problem.look.iconS
        color: problem.error !== "" ? problem.look.error : problem.look.surfaceVariantText
    }

    PopoutText {
        objectName: "sourceProblem"
        role: "quiet"
        width: problem.width - icon.width - problem.spacing
        text: problem.text
        wrapMode: Text.Wrap
    }
}
