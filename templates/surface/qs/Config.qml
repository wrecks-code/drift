pragma Singleton
import QtQuick
import Quickshell
import "kit/qs"
import "kit/qs/settings.js" as DS
import "parts/$id/defaults.js" as D

// Settings → $human, read live from the settings store ("$pid"); defaults in
// parts/$id/defaults.js. Motion and the darkening behind it are the shared ones (drift · Appearance).
// Readers use `Config.conf.<key>`; this file holds only what is derived from it.
Singleton {
    readonly property var conf: DS.read(DriftSettings.store("$pid"), D.defaults)
    readonly property var motion: DriftSettings.motion

    readonly property real dim: DriftSettings.dim
    // Size: the panel's width in px.
    readonly property int width: ({ small: 400, normal: 480, large: 600 })[conf.size] ?? 480
}
