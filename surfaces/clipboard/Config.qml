pragma Singleton
import QtQuick
import Quickshell
import "kit/qs"
import "kit/qs/settings.js" as DS
import "kit/qs/scale.js" as S
import "parts/clipboard/defaults.js" as D

// Values from the store "driftClipboard" (drift · Clipboard), read live from the settings store;
// defaults.js is that part's. `motion` = the shared Drift motion.
Singleton {
    readonly property var conf: DS.read(DriftSettings.store("driftClipboard"), D.defaults)
    readonly property var motion: DriftSettings.motion

    readonly property real dim: DriftSettings.dim
    // Size: everything in the panel times one factor (kit/qs/scale.js `steps`): its
    // width, a row's height, icon and text. It shows at most `rows` rows and is no taller than those
    // rows need.
    readonly property real scale: S.step(conf.size)
    // size-exempt: the clipboard panel's width, scaled by its own size setting
    readonly property int width: Math.round(780 * scale)
    readonly property int rowHeight: Math.round(Sizes.rowL * scale)
    // At Small the filter chips stay hidden until the pointer is over the search or Ctrl+Tab
    // switches the filter.
    readonly property bool chipsOnHover: conf.size === "small"
    readonly property int rows: 6
}
