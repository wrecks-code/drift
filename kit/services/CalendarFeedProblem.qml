import QtQuick
import "../qs"

// The line in both calendar popouts when the last fetch failed: why, and how old the copy is that
// they show (SourceProblem). Hidden while the feed is fine.
SourceProblem {
    what: "the calendar"
    error: CalendarFeed.error
    fetched: CalendarFeed.fetched
}
