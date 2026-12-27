import QtQuick
import "monitors.js" as Mon
import "bar-geometry.js" as Geo

// A "Show on" setting as connector names, left to right (monitors.js `showOn`). `value` is
// the stored setting; `tracker` a HyprMonitors { events: true }, or set `monitors` and `focused`
// by hand where the list is asked when something shows (the OSD).
QtObject {
    property var value: "focused"
    property HyprMonitors tracker: null
    // Hyprland's list, null until it is read.
    property var monitors: tracker ? tracker.known : null
    property string focused: tracker?.focused ?? ""

    readonly property var names: Mon.showOn(value, monitors ?? [], focused)
    // Quickshell's screens it covers. Before Hyprland's list is in, "All monitors" already means
    // every screen and a list of monitors none yet (nothing that comes and goes at the start); a
    // list that cannot be read means every screen, so nothing is lost.
    function pick(screens) {
        return Array.from(screens).filter(s => Geo.barOn(value, monitors, focused, s.name));
    }
}
