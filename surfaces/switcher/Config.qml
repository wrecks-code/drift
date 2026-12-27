pragma Singleton
import QtQuick
import Quickshell
import "kit/qs"
import "kit/qs/settings.js" as DS
import "kit/qs/scale.js" as S
import "parts/switcher/defaults.js" as D

// Values of drift · Switcher (store "driftSwitcher"), read live from
// settings.json; defaults.js is that part's. `motion` = the shared Drift motion.
Singleton {
    readonly property var conf: DS.read(DriftSettings.store("driftSwitcher"), D.defaults)
    readonly property var motion: DriftSettings.motion

    // Size: the panel's factor (kit/qs/scale.js `steps`) times its Normal, here the
    // height of a window preview in px.
    readonly property real scale: S.step(conf.size)
    // size-exempt: the switcher's preview height, scaled by its own size setting
    readonly property int previewHeight: Math.round(150 * scale)
    readonly property real dim: DriftSettings.dimLight
}
