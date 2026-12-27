.pragma library

// drift · Device Batteries: every setting and its default. Read by the settings page, the widget and
// the Peripherals service (kit/services, through its link) and the tests; nowhere else may repeat a default.
// others: when a device that is no controller shows in the bar: "low", "always" or "never".
var defaults = {
    others: "low",
    lowPercent: 20,
    lowAlert: true
};
