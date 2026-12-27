import QtQuick
import "../../kit"
import "../../kit/services"
import "defaults.js" as D

DriftPage {
    id: page
    store: "driftNextMeeting"
    defaults: D.defaults

    // The widget hides while the feed gives it nothing: the link says why.
    readonly property CalendarFeedState feed: CalendarFeedState {}

    DriftCard {
        title: "Look"
        description: "All-day events never count (All-Day Events shows them)"
        DriftTitleWidthRow { page: page; key: "titleWidth" }
        DriftSegments { page: page; key: "titleLeadMinutes"; description: "Without hovering, until it is no longer Now. Not in the compact form" }
        DriftSegments { page: page; key: "remindMinutes"; description: "A notification before each meeting, with Join where it has a link" }
        DriftSelect { page: page; key: "nowWindowMinutes"; description: "How long a meeting that began still shows as Now" }
    }

    DriftCard {
        title: "Agenda"
        description: "Opens from the pill, which hides after today's last meeting starts"
        DriftSegments { page: page; key: "agendaDays" }
    }

    DriftCard {
        title: "Related"
        DriftLink { to: "driftCalendar"; description: page.feed.problem ? page.feed.line : (target?.hint ?? target?.what ?? "") }
        DriftLink { to: "driftRegion"; description: "The language of the agenda's dates" }
    }
}
