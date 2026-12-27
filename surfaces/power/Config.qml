pragma Singleton
import QtQuick
import Quickshell
import "kit/qs"
import "kit/qs/settings.js" as DS
import "parts/power/defaults.js" as D

// Values from the store "driftPower" (drift · Power Menu), read live from the settings store;
// defaults.js is that part's. `motion` = the shared Drift motion.
Singleton {
    readonly property var conf: DS.read(DriftSettings.store("driftPower"), D.defaults)
    readonly property var motion: DriftSettings.motion

    readonly property real dim: DriftSettings.dim
    // The ids the menu shows (parts/power: "Actions shown"); empty: all of them.
    readonly property var actions: Array.isArray(conf.actions) ? conf.actions : []
    // One of the offered holds (parts/power/part.json `settings`), never shorter than a tap.
    readonly property int holdMs: Parts.option("driftPower", "holdMs", conf.holdMs, D.defaults.holdMs)
}
