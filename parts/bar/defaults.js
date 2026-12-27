.pragma library

// drift · Bar: every setting and its default. Read by the settings page, the widget or
// surface (via kit/qs/settings.js) and the tests; nowhere else may repeat a default.
// The layout: each zone's items in order (kit/bar/layout.js), the widget parts' ids (parts/<id>),
// "tray" and "workspaces" (dots, off by default), "separator" and "spacer". On a narrow bar the outer
// widgets go first: the drives before the load.
var defaults = {
    leftItems: ["windowTitle"],
    centerItems: ["weatherMoon", "time", "date"],
    rightItems: ["updateNews", "media", "networkTraffic", "separator", "performanceMonitor", "diskSpace", "separator", "tray", "separator", "notificationBell", "privacyIndicator", "keyboardLayout", "quickSettings"],
    // "Show on": "all" or a list of monitors (kit/qs/monitors.js).
    monitors: "all",
    // Height, text and icons together: "small", "normal" or "large".
    size: "normal",
    // The family of every icon in the pills: "drawn" (Drift's own, filled) or "material" (Material Symbols).
    iconFamily: "drawn",
    opacity: 60,
    blur: true,
    // The room a separator takes, and a spacer at least: "small", "normal" or "large".
    groupGap: "normal",
    // What a separator shows: "none", "dot" or "line".
    separator: "dot",
    // A soft background behind each run of widgets between separators and spacers.
    groupBackground: false,
    // Burn-in protection for OLED monitors, each off and, once on, on the monitors its own
    // "Show on" names ("all" or a list, kit/qs/monitors.js): hidden until the pointer touches the
    // top edge (the bar then slides in: it makes room for itself or, with autoHideMode "over", slides over the windows, which keep their size); the content
    // moved by up to shiftPixels px, one pixel every shiftMinutes; dimmed to dimOpacity % after
    // dimMinutes without input. surfaces/bar/bar/BarGuard.qml.
    // Hiding: "never", "smart" (only while a window reaches into the bar's strip) or
    // "always"; it was the switch autoHide (part.json migrates it).
    hideMode: "never",
    autoHideMonitors: "all",
    // When it slides in: "room" (the windows make room, once per show and hide) or "over" (over the windows).
    autoHideMode: "room",
    // The background opacity of a bar with auto-hide, in either mode; opacity above counts for the others.
    autoHideOpacity: 100,
    // How long the pointer rests on the top edge before the bar comes in, and how long after it
    // left the bar the bar goes.
    showAfterMs: 250,
    hideAfterMs: 800,
    pixelShift: false,
    pixelShiftMonitors: "all",
    shiftMinutes: 3,
    shiftPixels: 2,
    dimIdle: false,
    dimIdleMonitors: "all",
    dimMinutes: 5,
    dimOpacity: 30,
    // The wheel over an empty part of the bar goes to the next or previous workspace of its monitor.
    scrollWorkspaces: true
};
