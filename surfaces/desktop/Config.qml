pragma Singleton
import QtQuick
import Quickshell
import "kit/qs"
import "kit/qs/settings.js" as DS
import "parts/wallpaper/defaults.js" as W
import "parts/desktop/defaults.js" as D

// The desktop menu has no settings of its own (its page is only the on/off switch): its motion is the shared one of drift · Appearance.
// It reads the wallpaper's source, which says whether "Keep this wallpaper" has anything to keep.
Singleton {
    readonly property var conf: DS.read(DriftSettings.store("driftDesktop"), D.defaults)
    readonly property var motion: DriftSettings.motion
    readonly property bool online: DS.read(DriftSettings.store("driftWallpaper"), W.defaults).source !== "folder"
}
