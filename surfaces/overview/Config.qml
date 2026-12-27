pragma Singleton
import QtQuick
import Quickshell
import "kit/qs"
import "kit/qs/settings.js" as DS
import "parts/overview/defaults.js" as D
import "parts/wallpaper/defaults.js" as WD

// Values of drift · Overview (store "driftOverview"), read
// live from settings.json; defaults.js is that part's (linked). `motion` = the shared
// Drift motion settings (store "driftStyle").
Singleton {
    id: root

    readonly property var conf: DS.read(DriftSettings.store("driftOverview"), D.defaults)
    readonly property var motion: DriftSettings.motion
    // drift · Wallpaper's "One per monitor": the cards show each monitor's own picture.
    readonly property bool perMonitorWallpaper: DS.read(DriftSettings.store("driftWallpaper"), WD.defaults).perMonitor

    // "focused" (the monitor under the pointer) or "all" (DriftMonitors, without "these").
    readonly property bool onAll: conf.monitors === "all"
    readonly property int perColumn: 5
    readonly property real cardSize: conf.cardSize / 100
    readonly property int gap: Sizes.spaceXL
    readonly property real zoom: 1.05
    readonly property real dim: DriftSettings.dim
}
