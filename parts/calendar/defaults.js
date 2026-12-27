.pragma library

// drift · Calendar: the settings Next Meeting and All-Day Events share, with their defaults. Read
// by the settings page, both widgets (Calendar.qml), drift-calendar (refreshMinutes) and the tests;
// nowhere else may repeat a default. The feed itself is ~/.config/drift/calendar-url.
var defaults = {
    // drift-calendar fetches the feed again once its copy is this old; the widgets read the copy.
    refreshMinutes: 5,
    // An event whose title starts with one of them and a colon counts as cancelled.
    cancelledPrefixes: ["Canceled", "Cancelled"],
    // Whole titles (after stripPattern) that no widget shows.
    hideTitles: [],
    // A regular expression removed from every title ("" = none).
    stripPattern: "",
    // A shell command line: the Calendar button in both popouts ("" = no button).
    calendarCommand: "",
    // A click on an agenda row opens the event's own link; without one, this link with {date}
    // replaced by the day. Empty: such rows are not clickable.
    dayLink: ""
};
