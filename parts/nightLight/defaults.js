.pragma library

// drift · Night Light: every setting and its default. Read by the settings page, the widget or
// surface (via kit/qs/settings.js) and the tests; nowhere else may repeat a default.
var defaults = {
    nightTemp: 2700,
    schedule: "sun",
    nightStart: "21:00",
    nightEnd: "07:00",
    fadeMinutes: 60,
    skipHdr: true
};
