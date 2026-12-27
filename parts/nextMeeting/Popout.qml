import QtQuick
import "../../kit/qs"
import "../../kit/services"
import "meetings.js" as M
import "../../kit/services/calendar-events.js" as E
import "../../kit/bar/clock.js" as Clock
import "../../kit/bar/dates.js" as Dates
import "../../kit/bar/duration.js" as Dur

// drift · Next Meeting's popout: today, or the next days (agendaDays), each meeting with its time
// and place, past ones faded, the running one marked; Join opens its meeting link, a click on the row
// the event itself (its own link, else the day in the web calendar: `dayLink`; neither: not clickable). A day's all-day
// events are one dim line under its heading, never a card.
PopoutColumn {
    id: popout

    // The calendar app may have come or gone since the last look.
    Component.onCompleted: meetings?.calendar.lookUp()

    property var look: ({})
    property Meetings meetings: null
    readonly property var rows: M.agenda(meetings?.events ?? [], meetings?.now ?? 0)
    // A command for the host to start once its popout has closed (bar.launch): an event or Join's
    // link in the browser, the calendar app.
    signal open(var command, string name)

    function openLink(url) {
        if (url !== "")
            open(["xdg-open", url], "event");
    }


    function timeLabel(ev) {
        return Clock.range(ev.start, ev.end, look);
    }

    function dayLabel(row) {
        const date = Dates.text(row.day, "long", popout.look);
        return row.when === "today" ? "Today · " + date : row.when === "tomorrow" ? "Tomorrow · " + date : date;
    }

    CalendarFeedProblem {
        look: popout.look
    }

    EmptyState {
        visible: popout.rows.length === 0
        width: parent.width
        iconName: "event_available"
        text: popout.meetings.conf.agendaDays === 1 ? "No meetings today" : "No meetings in the next " + Dur.days(popout.meetings.conf.agendaDays)
    }

    Column {
        id: list
        width: parent.width
        spacing: Sizes.spaceXXS

        // A meeting that comes or goes grows in or shrinks away; keyed by day and meeting.
        KeyedColumn {
            width: parent.width
            gap: Sizes.spaceXXS
            source: {
                let day = "";
                return popout.rows.map(r => {
                    if (r.kind === "day")
                        day = String(r.day);
                    return Object.assign({ rowKey: r.kind + "|" + day + "|" + (r.ev ? (r.ev.uid ?? "") + r.ev.start + r.ev.summary : "") }, r);
                });
            }
            key: r => r.rowKey

            delegate: Item {
                id: entry
                required property var modelData
                readonly property bool isDay: modelData.kind === "day"
                readonly property bool isAllDay: modelData.kind === "allDay"
                readonly property bool isEvent: modelData.kind === "event"
                readonly property var ev: modelData.ev ?? null
                readonly property string ph: isEvent ? M.phase(ev, popout.meetings.now) : ""
                readonly property string url: isEvent ? M.link(ev) : ""
                readonly property string target: isEvent ? M.eventLink(ev, popout.meetings.calendar.dayLink) : ""

                width: list.width
                implicitHeight: isDay ? dayText.implicitHeight : isAllDay ? quiet.implicitHeight : meeting.implicitHeight

                PopoutText {
                    id: dayText
                    role: "title"
                    visible: entry.isDay
                    topPadding: Sizes.spaceS
                    bottomPadding: Sizes.spaceXXS
                    text: entry.isDay ? popout.dayLabel(entry.modelData) : ""
                }

                PopoutText {
                    id: quiet
                    role: "quiet"
                    visible: entry.isAllDay
                    width: parent.width
                    leftPadding: Sizes.spaceM
                    rightPadding: Sizes.spaceM
                    bottomPadding: Sizes.spaceXXS
                    text: entry.isAllDay ? entry.modelData.titles.join(" · ") : ""
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                }

                // A running meeting's time left as water under its row.
                ProgressWater {
                    id: water
                    anchors.fill: meeting
                    radius: meeting.radius
                    level: entry.ph === "now" ? M.left(entry.ev, popout.meetings.now) : 0
                }

                // The meeting: a click opens it (nothing to open: a plain row), Join its call.
                PopoutRow {
                    id: meeting
                    visible: entry.isEvent
                    width: parent.width
                    name: entry.ev?.summary || "(no title)"
                    clickable: entry.target !== ""
                    opacity: entry.ph === "past" ? Colours.quietLevel : 1
                    onClicked: popout.openLink(entry.target)
                    text: (entry.ph === "now" ? "Now · " : "") + (entry.ev?.summary || "(no title)")
                    description: entry.ev ? popout.timeLabel(entry.ev) + (water.visible ? " · " + Dur.spoken(E.endMs(entry.ev) - popout.meetings.now, 2, "min") + " left" : "") + (entry.ev.location ? " · " + entry.ev.location : "") : ""
                    trailing: entry.ph !== "past" && entry.url !== "" ? joinButton : null

                    Component {
                        id: joinButton
                        PillButton {
                            text: "Join"
                            onClicked: popout.openLink(entry.url)
                        }
                    }
                }
            }
        }
    }

    PopoutFooter {
        PillButton {
            visible: !!popout.meetings?.calendar.hasApp
            text: "Calendar"
            onClicked: popout.open(popout.meetings.calendar.appCommand, "calendar")
        }
    }
}
