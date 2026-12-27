pragma Singleton
import QtQuick
import Quickshell
import "kit/qs"
import "kit/qs/settings.js" as DS
import "kit/qs/bar-geometry.js" as Geo
import "parts/notifications/defaults.js" as D
import "parts/bar/defaults.js" as BarD
import "parts/hypr/defaults.js" as HyprD
import "parts/dock"

// Values of drift · Notifications (store "driftNotifications"), read live from settings.json;
// defaults.js is that part's. `motion` = the shared Drift motion.
Singleton {
    id: root

    readonly property var conf: DS.read(DriftSettings.store("driftNotifications"), D.defaults)
    readonly property var motion: DriftSettings.motion

    // The popups line up with the Drift bar's popouts and with the windows (kit/qs/bar-geometry.js):
    // Hyprland's outer gap to the screen's right and bottom edge, and at the top below the bar
    // (Settings → Bar → Size) on a monitor it stands on (Bar → Show on), else the outer gap.
    readonly property var barConf: DS.read(DriftSettings.store("driftBar"), BarD.defaults)
    readonly property var hyprConf: DS.read(DriftSettings.store("driftHypr"), HyprD.defaults)
    readonly property int gap: Geo.outerGap(hyprConf)
    // Hyprland's monitors (null until read), for a bar on some monitors only (kit/qs HyprMonitors).
    property HyprMonitors tracker: HyprMonitors {
        events: true
    }
    readonly property var monitors: tracker.known
    // At the bottom the popups sit above the dock where it shows.
    property DockRoom dock: DockRoom {
        appid: "driftnotifications"
    }
    readonly property string focused: tracker.focused

    function top(screenName) {
        return Geo.topOn(Geo.barOn(barConf.monitors, monitors, focused, screenName), barConf.size, gap);
    }

}
