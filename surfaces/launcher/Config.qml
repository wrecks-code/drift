pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "kit/qs"
import "kit/qs/settings.js" as DS
import "kit/qs/scale.js" as S
import "parts/launcher/defaults.js" as D
import "parts/dock/defaults.js" as DockD
import "parts/dock/geometry.js" as DockGeo
import "parts/landing/defaults.js" as LandingD

// Values of drift · Launcher (store "driftLauncher"), read
// live from settings.json; defaults.js is that part's (linked). `motion` = the shared
// Drift motion settings (store "driftStyle").
Singleton {
    id: root

    readonly property var conf: DS.read(DriftSettings.store("driftLauncher"), D.defaults)
    readonly property var motion: DriftSettings.motion

    // Results per kind while typing: fixed counts, each kind but apps can be switched off.
    readonly property int appResults: 5
    readonly property int windowResults: conf.windows ? 4 : 0
    readonly property int settingsResults: conf.settingsPages ? 3 : 0
    readonly property int fileResults: conf.files ? 3 : 0
    readonly property int recentResults: conf.recent ? 8 : 0
    readonly property real scale: S.step(conf.size)
    // One size: the most-used icons and the panel width follow `scale` (Size: Small / Normal / Large).
    // size-exempt: a favourite's icon on the empty pill, scaled with the launcher (l.s)
    readonly property int favoriteSize: 52
    // size-exempt: the launcher's width, scaled by its own size setting
    readonly property int panelWidth: Math.round(760 * scale)
    readonly property real topOffset: 0.22
    readonly property real dim: DriftSettings.dim
    readonly property real panelOpacity: DriftSettings.panelOpacity
    readonly property real zoom: 1.35
    // A result row's selected icon grows less than a favourite: at 1.35 an icon whose art fills its
    // square (Papirus' Settings gear) reached the selection bar and outweighed the rows below.
    readonly property real rowZoom: 1.15
    readonly property bool shadow: DriftSettings.shadow

    // drift · Landing (store "driftLanding", defaults parts/landing/defaults.js): the
    // launcher on an empty workspace (Launcher.qml, mode "landing").
    readonly property var landingConf: DS.read(DriftSettings.store("driftLanding"), LandingD.defaults)
    readonly property int landingWindowCount: 4
    // colour-exempt: the side cards' level at rest, brought to full as the pointer nears them
    readonly property real landingOpacity: 0.8

    // Space the result list leaves free at the bottom of the screen: the dock's whole window (its
    // hover zone, parts/dock/geometry.js) plus a gap, so the pointer leaving the last row doesn't wake
    // the dock.
    readonly property var dockConf: DS.read(DriftSettings.store("driftDock"), DockD.defaults)
    readonly property int dockReserve: conf.showDock ? DockGeo.winHeight(dockConf.iconSize, dockConf.magnification / 100) + 32 : 40
}
