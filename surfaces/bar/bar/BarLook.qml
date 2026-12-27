pragma Singleton
import QtQuick
import Quickshell
import "../kit/qs"
import "../kit/qs/look.js" as L
import "../kit/qs/palette.js" as P
import "../kit/qs/bar-geometry.js" as Geo
import "../kit/qs/settings.js" as DS
import "../parts/hypr/defaults.js" as HyprD
import qs

// The `look` the kit widgets draw with in the Drift bar (kit/qs/look.js: drift()), and the bar's
// own measures. Settings → Bar → Size sets the strip's height, the pills' and the bar's text and
// icons together; Normal is a 44 px strip with 12 px to the screen edges, 30 px pills.
Singleton {
    // Per size: the strip, the pills in it, and the factor for the bar's text and icon sizes
    // (kit/qs/bar-geometry.js, which the notification popups read too).
    readonly property var size: Geo.size(Config.size)

    readonly property int thickness: size.thickness
    readonly property int pillHeight: size.pillHeight
    // The strip's distance to the screen's edges.
    readonly property int gap: Geo.EDGE
    // Hyprland's gaps_out (drift · Windows → Gaps): windows start this far below the strip.
    readonly property int outerGap: Geo.outerGap(DS.read(DriftSettings.store("driftHypr"), HyprD.defaults))
    // The strip's inner padding at each end, before the first pill's own padding.
    readonly property int innerPadding: Sizes.spaceS
    // Popouts start where windows do: under the reserved strip plus Hyprland's gaps_out.
    readonly property int popoutTop: Geo.popoutTop(Config.size, outerGap)
    readonly property real radius: Sizes.radiusM

    readonly property var theme: DriftSettings.theme
    readonly property color background: P.role(theme, "surface")

    // The same look with every Drift motion landing at once (Appear: `instant`), for a bar that is
    // hidden or has just come back (BarStrip.calm).
    readonly property var calmLook: Object.assign({}, look, { motion: Object.assign({}, look.motion, { instant: true }) })

    // The bar's text and icons follow the size; popouts (smaller and panel text) keep theirs.
    readonly property var look: {
        const base = L.drift(theme, DriftSettings.font, DriftSettings.motion, DriftSettings.dateLocale, { corner: DriftSettings.cornerScale, mono: DriftSettings.monoFont, timeFormat: DriftSettings.timeFormat });
        const f = size.scale;
        base.iconFamily = Config.iconFamily;
        return f === 1 ? base : L.withOldNames(Object.assign(base, {
            pillScale: f,
            textSize: Math.round(base.textSize * f),
            iconSize: Math.round(base.iconSize * f),
            barIcon: Math.round(base.barIcon * f),
            pillGapXS: Math.round(base.pillGapXS * f),
            pillGapSM: Math.round(base.pillGapSM * f),
            pillGapS: Math.round(base.pillGapS * f),
            dotGap: Math.round(base.dotGap * f),
            gaugeSize: Math.round(base.gaugeSize * f),
            meterWidth: Math.max(3, Math.round(base.meterWidth * f)),
            lineWidth: Math.max(2, Math.round(base.lineWidth * f))
        }));
    }
}
