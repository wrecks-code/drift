.pragma library

// drift · Landing: every setting and its default. Read by the settings page, the launcher surface
// (parts/landing/defaults.js, through kit/qs/settings.js) and the tests; nowhere else may
// repeat a default.
var defaults = {
    showOnEmpty: true,
    afterClose: false,
    onPointer: true,
    toLastWorkspace: true,
    sideScreens: "all",
    cardStyle: "preview",
    order: "workspace",
    recentPicks: false
};
