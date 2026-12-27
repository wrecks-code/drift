import QtQuick
import "../../kit"
import "../../kit/services"
import "defaults.js" as D

DriftPage {
    id: page
    store: "driftAllDayEvents"
    defaults: D.defaults

    // The widget hides while the feed gives it nothing: the link says why.
    readonly property CalendarFeedState feed: CalendarFeedState {}

    DriftCard {
        title: "Look"
        DriftTitleWidthRow { page: page; key: "titleWidth" }
    }

    DriftCard {
        title: "Related"
        DriftLink { to: "driftCalendar"; description: page.feed.problem ? page.feed.line : (target?.hint ?? target?.what ?? "") }
    }
}
