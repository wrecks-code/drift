import QtQuick
import Quickshell.Io
import "../../kit"
import "../../kit/motion"
import "../../kit/qs"
import "../../kit/services"
import "defaults.js" as D
import "../../kit/qs/fields.js" as Fields
import "feeds.js" as F

// drift · Calendar: the feed Next Meeting and All-Day Events share, with its state (the last fetch,
// why it failed). Each widget's own page keeps only how it looks in the bar.
DriftPage {
    id: page
    store: "driftCalendar"
    defaults: D.defaults

    readonly property CalendarFeedState feed: CalendarFeedState {}

    // The feeds: ~/.config/drift/calendar-url, one per line, never settings.json. The page
    // shows each by its name and host only; drift-calendar --set-feeds writes the file from stdin
    // (0600, no address on a command line), the bar reads it again within a minute.
    property var feeds: []
    readonly property LiveFile feedsFile: LiveFile {
        path: Paths.config + "/calendar-url"
        onRead: text => page.feeds = F.parse(text)
    }
    property string pending: ""
    property string setError: ""
    function saveFeeds(list) {
        if (setRun.running)
            return;
        pending = F.text(list);
        setError = "";
        setRun.stdinEnabled = true;
        setRun.running = true;
    }
    readonly property Process setRun: Process {
        command: [Paths.tool("drift-calendar"), "--set-feeds"]
        onStarted: {
            write(page.pending);
            page.pending = "";
            stdinEnabled = false;
        }
        stderr: StdioCollector {
            onStreamFinished: page.setError = text.replace(/^drift-calendar: /, "").trim()
        }
        onExited: code => {
            page.pending = "";
            if (code !== 0)
                return;
            page.feedsFile.reload();
            page.adding = false;
            feedAddress.text = feedName.text = "";
        }
    }
    // "Test": every feed downloaded now, a line each (how many events, or why not).
    property var tested: []
    readonly property Process testRun: Process {
        command: [Paths.tool("drift-calendar"), "--test"]
        stdout: StdioCollector {
            onStreamFinished: page.tested = F.testLines(text)
        }
    }

    // Adds what the two fields hold; they empty and shut once the file has it.
    property bool adding: false
    function addFeed() {
        const f = F.entry(feedAddress.text, feedName.text);
        if (f)
            saveFeeds(feeds.concat([f]));
    }

    DriftCard {
        title: "Calendars"
        description: "Next Meeting and All-Day Events in the bar show their events"

        DriftNote {
            objectName: "feedState"
            visible: page.feeds.length > 0
            text: page.feed.line
            kind: page.feed.problem ? "warning" : "info"
        }
        DriftEmpty {
            visible: page.feeds.length === 0
            iconName: "calendar_month"
            text: "No calendar yet"
        }
        Repeater {
            model: page.feeds
            DriftRow {
                id: feedRow
                required property var modelData
                required property int index
                objectName: "feed-" + index
                iconName: "event"
                text: modelData.name || ("Calendar " + (index + 1))
                description: F.masked(modelData.source)
                DriftRemoveButton {
                    anchors.verticalCenter: parent.verticalCenter
                    onConfirmed: page.saveFeeds(page.feeds.filter((_, i) => i !== feedRow.index))
                }
            }
        }
        DriftRow {
            objectName: "addCalendar"
            iconName: page.adding ? "expand_less" : "add"
            text: "Add calendar"
            clickable: true
            onClicked: page.adding = !page.adding
            below: Fold {
                width: parent.width
                open: page.adding
                cfg: Ui.motion
                onOpenChanged: {
                    if (open)
                        feedAddress.input.forceActiveFocus();
                }

                Column {
                    width: parent.width
                    spacing: Ui.spaceM

                    DriftField {
                        id: feedAddress
                        objectName: "feedAddress"
                        width: parent.width
                        kind: "secret"
                        label: "Address"
                        error: page.setError !== ""
                        description: page.setError !== "" ? page.setError : "Its iCalendar link, or an .ics file; it stays on this computer"
                        placeholderText: "https://…/calendar.ics"
                        onAccepted: page.addFeed()
                    }
                    DriftField {
                        id: feedName
                        objectName: "feedName"
                        width: parent.width
                        label: "Name (optional)"
                        placeholderText: "Work"
                        maximumLength: 40
                        onAccepted: page.addFeed()
                    }
                    PillButton {
                        objectName: "addFeed"
                        anchors.right: parent.right
                        text: page.setRun.running ? "Adding…" : "Add"
                        on: true
                        enabled: !page.setRun.running && feedAddress.text.trim() !== ""
                        onClicked: page.addFeed()
                    }
                }
            }
        }
        DriftRow {
            objectName: "feedTest"
            visible: page.feeds.length > 0
            iconName: "network_check"
            text: page.testRun.running ? "Checking…" : "Check them now"
            description: page.tested.length ? page.tested.join("\n") : "Says how many events each holds, or why it can't be read"
            clickable: !page.testRun.running
            onClicked: {
                page.tested = [];
                page.testRun.running = true;
            }
        }
        DriftSegments { page: page; key: "refreshMinutes" }
    }

    DriftCard {
        title: "Advanced"
        collapsible: true
        expanded: false
        description: "Which events count, and what opens the calendar"

        DriftList { page: page; key: "hideTitles"; text: "Skip these titles"; description: "The whole title (Out of office); Enter adds it" }
        DriftList { page: page; key: "cancelledPrefixes"; text: "Cancelled when the title starts with"; description: "Followed by a colon in the title (Canceled: Weekly); Enter adds it" }
        DriftText { page: page; key: "stripPattern"; description: "A regular expression; what it matches leaves the title"; check: t => Fields.regex(t) }
        DriftText { page: page; key: "calendarCommand"; description: "A command line the Calendar button runs instead; empty: the app"; placeholderText: "xdg-open https://calendar.example.com" } // needs-exempt: a placeholder, the page runs nothing
        DriftText { page: page; key: "dayLink"; description: "A web link for a meeting without one, {date} as the day"; placeholderText: "https://calendar.example.com/day/{date}"; check: t => Fields.contains(t, ["{date}"]) }
    }

    DriftCard {
        title: "Related"
        DriftLink { to: "driftNextMeeting" }
        DriftLink { to: "driftAllDayEvents" }
        DriftLink { to: "driftDefaultApps"; description: "The app the Calendar button opens" }
        DriftLink { to: "driftRegion" }
    }
}
