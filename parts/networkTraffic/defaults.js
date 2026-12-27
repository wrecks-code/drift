.pragma library

// drift · Network Traffic: every setting and its default. Read by the settings page, the widget or
// surface (via kit/qs/settings.js) and the tests; nowhere else may repeat a default.
var defaults = {
    arrowStyle: "tray",
    style: "rates",
    unit: "MB",
    showUnit: true,
    showTopApp: false,
    downThreshold: 8,
    upThreshold: 2
};
