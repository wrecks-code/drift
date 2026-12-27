pragma Singleton
import QtQuick
import Quickshell
import "kit/qs"
import "kit/qs/settings.js" as DS
import "parts/bar/defaults.js" as D
import "kit/bar/layout.js" as Layout

// Values of Settings → Bar ("driftBar"), read live from the settings
// store (each widget gets its own from its slot). `motion` = the shared Drift motion.
Singleton {
    readonly property var conf: DS.read(DriftSettings.store("driftBar"), D.defaults)
    readonly property var motion: DriftSettings.motion

    // Each zone's items: widget ids, "separator", "spacer" (kit/bar/layout.js).
    readonly property var layout: Layout.read(conf)
    readonly property var left: layout.left
    readonly property var center: layout.center
    readonly property var right: layout.right
    readonly property real opacity: Parts.clamp("driftBar", "opacity", conf.opacity, D.defaults.opacity) / 100
    // Between two widgets side by side: fixed, no option.
    readonly property int pillGap: Sizes.spaceXXS
    // The room a separator takes (its mark in the middle) and a spacer at least, by the
    // "Spacing" segment (a number from before the segments: part.json's migration).
    readonly property string spacing: option("groupGap")
    readonly property int groupGap: groupGaps()[spacing]
    // Height, text and icons together (BarLook's measures).
    readonly property string size: option("size")

    // The separator's room by "Spacing", on the space steps: Small a gap, Normal a wide one,
    // Large two gaps.
    function groupGaps() {
        return {
            small: Sizes.spaceM,
            normal: Sizes.spaceXL,
            large: 2 * Sizes.spaceL
        };
    }

    // A stored value inside its declaration (parts/bar/part.json `settings`), else the default.
    function option(key) {
        return Parts.option("driftBar", key, conf[key], D.defaults[key]);
    }
    function clamp(key) {
        return Parts.clamp("driftBar", key, conf[key], D.defaults[key]);
    }
    // The family of every icon in the pills: "drawn" or "material" (kit/bar/FamilyIcon.qml).
    readonly property string iconFamily: option("iconFamily")
    // Burn-in protection: each switch, and the monitors it is on ("all" or a list). The
    // numbers come typed from parts/bar/defaults.js (DS.read); their ranges and choices are the
    // declaration's (part.json `settings`), the same the page offers.
    // "never", "smart" or "always".
    readonly property string hideMode: option("hideMode")
    // "room" or "over": whether the shown bar takes its strip from the windows.
    readonly property string autoHideMode: option("autoHideMode")
    readonly property real autoHideOpacity: clamp("autoHideOpacity") / 100
    readonly property int showAfterMs: option("showAfterMs")
    readonly property int hideAfterMs: option("hideAfterMs")
    readonly property bool pixelShift: conf.pixelShift === true
    readonly property int shiftMinutes: option("shiftMinutes")
    readonly property int shiftPixels: Math.round(clamp("shiftPixels"))
    readonly property bool dimIdle: conf.dimIdle === true
    readonly property int dimMinutes: option("dimMinutes")
    readonly property real dimOpacity: clamp("dimOpacity") / 100
}
