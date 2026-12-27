.pragma library

// drift · Power Menu: every setting and its default. Read by the settings page, the surface (via
// kit/qs/settings.js) and the tests; nowhere else may repeat a default.
var defaults = {
    defaultAction: "poweroff",
    // The ids the menu shows; empty: every one.
    actions: [],
    holdMs: 250,
    batteryAlerts: true,
    batteryLowThreshold: 20,
    batteryCriticalThreshold: 10,
    // A minute after the critical warning: off, suspend or hibernate.
    batteryCriticalAction: "off"
};
