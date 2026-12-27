import QtQuick
import "../../kit/qs"
import "../../kit/services"
import "allday.js" as A
import "../../kit/bar/dates.js" as Dates

// drift · All-Day Events' popout: today's events with their full titles, a multi-day one with its
// range; the Calendar button opens the calendar app (Settings → Calendar).
PopoutColumn {
    id: popout

    // The calendar app may have come or gone since the last look.
    Component.onCompleted: days?.calendar.lookUp()

    property var look: ({})
    property AllDay days: null
    readonly property var items: days?.items ?? []
    // The calendar app's command line; the host starts it once its popout has closed (bar.launch).
    signal open(var command)


    function dayLabel(iso) {
        return Dates.text(new Date(iso + "T00:00:00"), "day", popout.look);
    }

    CalendarFeedProblem {
        look: popout.look
    }

    EmptyState {
        visible: popout.items.length === 0
        width: parent.width
        iconName: "event_available"
        text: "No all-day events today"
    }

    // Keyed: Refresh fades an event in or out instead of rebuilding the list.
    KeyedColumn {
        width: popout.width
        gap: popout.spacing
        source: popout.items
        key: e => e.title + "|" + e.from + "|" + e.to

        // A plain row (nothing to open): the title, the days it spans under it.
        delegate: Component {
            PopoutRow {
                required property var modelData
                width: popout.width
                clickable: false
                text: modelData.title
                textLines: 3
                description: modelData.from !== "" ? popout.dayLabel(modelData.from) + " – " + popout.dayLabel(modelData.to) : ""
            }
        }
    }

    PopoutFooter {
        PillButton {
            visible: !!popout.days?.calendar.hasApp
            text: "Calendar"
            onClicked: popout.open(popout.days.calendar.appCommand)
        }
    }
}
