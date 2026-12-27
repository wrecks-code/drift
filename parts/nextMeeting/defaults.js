.pragma library

// drift · Next Meeting: every setting and its default. Read by the settings page, the widget and
// the tests; nowhere else may repeat a default. The feed and what counts (cancelled, hidden titles,
// the calendar app, the day link) are drift · Calendar's (parts/calendar).
var defaults = {
    // The short form at rest (icon and countdown); the title shows while the pointer rests on the pill
    // and by itself shortly before a meeting (titleLeadMinutes).
    display: "hover",
    // The title shows without hover from this many minutes before the start until the meeting is no
    // longer "now" (0: only on hover). Not in the compact form.
    titleLeadMinutes: 15,
    nowWindowMinutes: 5,
    agendaDays: 1,
    // A notification this many minutes before each meeting (0: none).
    remindMinutes: 0,
    titleWidth: 320
};
