pragma Singleton
import QtQuick
import Quickshell
import "kit/qs"
import "kit/qs/settings.js" as DS
import "parts/osd/defaults.js" as D

// Values of drift · OSD (store "driftOsd"), read live from
// settings.json; defaults.js is that part's. `motion` = the shared Drift motion.
Singleton {
    readonly property var conf: DS.read(DriftSettings.store("driftOsd"), D.defaults)
    readonly property var motion: DriftSettings.motion
}
