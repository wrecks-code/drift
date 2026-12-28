pragma Singleton
import QtQuick
import Quickshell
import "../qs"
import "../qs/settings.js" as DS
import "weather.js" as W
import "defaults.js" as D
// Links to parts/region/defaults.js and parts/power/defaults.js (parts/style/part.json "links"):
// the kit is also loaded where no parts/ sits next to it.
import "region-defaults.js" as RegionD
import "power-defaults.js" as PowerD

// What the services take from the user's settings and state: drift · Region & Location
// (driftRegion: the location, °C or °F, the wind's unit, the public holidays), the "driftServices" group of
// ~/.config/drift/settings.json (app id substitutions; defaults in defaults.js here), drift · Power
// Menu's battery line, and ~/.local/state/drift/session.json (hidden audio devices, the last player
// and brightness device: Media and Brightness write those through remember()). A per-device volume
// cap the old shell kept there is no longer read: no page showed it.
Singleton {
    id: root

    readonly property var settings: DS.read(DriftSettings.store("driftServices"), D.defaults)
    readonly property var session: DriftSession.values

    readonly property var hiddenOutputs: session.hiddenOutputDeviceNames ?? []
    readonly property var hiddenInputs: session.hiddenInputDeviceNames ?? []
    readonly property var appIdSubstitutions: settings.appIdSubstitutions
    readonly property string lastPlayerIdentity: session.lastPlayerIdentity ?? ""
    readonly property string lastBrightnessDevice: session.lastBrightnessDevice ?? ""
    // A value of session.json, written only when it changed.
    function remember(key, value) {
        if (value && session[key] !== value)
            DriftSession.set(key, value);
    }
    readonly property int batteryLowThreshold: DS.read(DriftSettings.store("driftPower"), PowerD.defaults).batteryLowThreshold

    // The one location of weather, sky, ISS and night light: { lat, lon } when it is set by hand
    // on the Region & Location page, null without one. With `autoLocation` on, the Weather
    // service and drift-night-light then find it from the internet address; off, there is none.
    readonly property var region: DS.read(DriftSettings.store("driftRegion"), RegionD.defaults)
    readonly property var location: W.parseCoords(region.latitude + "," + region.longitude)
    readonly property bool autoLocation: region.autoLocation
    readonly property real elevation: parseFloat(region.elevation) || 0
    readonly property bool useFahrenheit: region.fahrenheit
    readonly property string windUnit: region.windUnit
    readonly property string holidays: region.holidays
}
