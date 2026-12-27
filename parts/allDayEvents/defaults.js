.pragma library

// drift · All-Day Events: every setting and its default. Read by the settings page, the widget and
// the tests; nowhere else may repeat a default. The feed and what counts (cancelled, hidden titles,
// what is removed from titles, the calendar app) are drift · Calendar's (parts/calendar).
var defaults = {
    // The short form at rest ("Holiday"), the whole title while the pointer rests on the pill.
    display: "hover",
    // The widest a title gets in the full form, in px; longer ones end in …
    titleWidth: 320
};

// A title without a colon is cut to this many characters in the short form.
var shortChars = 12;
