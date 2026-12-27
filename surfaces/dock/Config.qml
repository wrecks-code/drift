pragma Singleton
import QtQuick
import Quickshell
import "kit/qs"
import "kit/qs/settings.js" as DS
import "parts/dock/defaults.js" as D
import "parts/dock/geometry.js" as Geo
import "parts/landing/defaults.js" as LandingD

// Values of drift · Dock (store "driftDock"), read live
// from settings.json; defaults.js is that part's (linked). `motion` = the shared drift
// UI motion settings (store "driftStyle").
Singleton {
    id: root

    readonly property var conf: DS.read(DriftSettings.store("driftDock"), D.defaults)
    readonly property var motion: DriftSettings.motion
    // drift · Landing comes up on an empty workspace (launcher, store "driftLanding").
    readonly property var landingConf: DS.read(DriftSettings.store("driftLanding"), LandingD.defaults)

    readonly property real magnification: Parts.clamp("driftDock", "magnification", conf.magnification, D.defaults.magnification) / 100
    readonly property int bottomGap: Geo.bottomGap
    // Shadow is shared with the other surfaces (Appearance → Look).
    readonly property bool shadow: DriftSettings.shadow
    // "never", "smart" or "always"; anything else is the default, as on the bar: the
    // choices are parts/dock/part.json's `settings`.
    readonly property string hideMode: option("hideMode")
    readonly property real triggerWidth: Geo.triggerWidth
    readonly property int triggerHeight: Geo.triggerHeight
    // The pointer resting on the edge before it comes up, and gone before it goes.
    readonly property int showAfterMs: option("showAfterMs")
    readonly property int hideAfterMs: option("hideAfterMs")

    function option(key) {
        return Parts.option("driftDock", key, conf[key], D.defaults[key]);
    }
}
