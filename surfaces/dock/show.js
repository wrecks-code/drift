.pragma library
// Whether the dock is up on its monitor (Dock.qml `shown`), from what holds it there. `s`:
//   fullscreenHere, overLauncher: a fullscreen window on this monitor; the launcher open over it
//   count: apps in the dock
//   held, externalHeld, menuOpen: the pointer at the edge or over it; the launcher or the settings
//     page holding it; its menu open
//   urgentHere, attention: an app here wants attention; drift · Dock "Attention" ("show" brings the
//     dock up for it, "mark" only marks the icon)
//   hideMode, overlapped, awaitingLanding: "smart" | "always" | "never"; a window covers it;
//     Landing may come up on this empty workspace in a moment
// The launcher brings the dock up over fullscreen games too.
function shown(s) {
    if ((s.fullscreenHere && !s.overLauncher) || s.count <= 0)
        return false;
    if (s.held || s.externalHeld || s.menuOpen)
        return true;
    if (s.urgentHere && s.attention !== "mark")
        return true;
    return s.hideMode === "never" || (s.hideMode === "smart" && !s.overlapped && !s.awaitingLanding);
}
