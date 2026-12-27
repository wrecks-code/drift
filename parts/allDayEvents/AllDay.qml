import QtQuick
import "../../kit/qs"
import "../../kit/services"
import "allday.js" as A

// drift · All-Day Events' data: today's all-day events from the calendar feed (CalendarFeed, read
// once for every bar). Cancelled ones, hidden titles and what titles lose are drift · Calendar's
// (Calendar.qml).
QtObject {
    id: root

    property var conf: ({})
    property var feed: CalendarFeed.events
    readonly property Calendar calendar: Calendar {}
    property string today: Now.today
    readonly property var items: A.entries(calendar.clean(feed), today)

    // Downloads the feed now; every bar reads it once drift-calendar is done.
    function refetch() {
        CalendarFeed.refetch();
    }
}
