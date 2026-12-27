.pragma library

// drift · Work Time: every setting and its default. Read by the settings page, the widget and the
// tests; nowhere else may repeat a default. The files are the machine's own (a time-tracking
// script writes them); empty = the widget shows nothing. show: "left" = time left to the target (or
// overtime), "worked" = time worked today.
var defaults = {
    targetHours: 8,
    show: "left",
    workFile: "",
    pauseFile: ""
};
