pragma Singleton
import QtQuick
import Quickshell
import "kit/qs"

// The password dialog has no settings of its own: motion and the darkening behind it are the
// shared ones of drift · Appearance.
Singleton {
    readonly property var motion: DriftSettings.motion
    readonly property real dim: DriftSettings.dim
}
