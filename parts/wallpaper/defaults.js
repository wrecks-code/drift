.pragma library

// drift · Wallpaper: every setting and its default. drift-wallpaper reads this file too
// (a key that is not set, or empty, has the default here; nothing repeats it). The picture itself is not a setting: it is in Drift's
// session.json (DriftSession).
var defaults = {
    rotate: false,
    rotateMode: "interval",
    rotateIntervalSeconds: 300,
    rotateAt: "06:00",
    shuffle: false,
    subfolders: false,
    folder: "",
    transition: "fade",
    fit: "fill",
    perMonitor: false,
    source: "folder",
    search: "landscape",
    moreLikeKept: true,
    keepFolder: "~/Pictures/wallpapers",
    shownLimit: 50
};
