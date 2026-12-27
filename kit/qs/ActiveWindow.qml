pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Hyprland

// The focused window: Hyprland.activeToplevel, but null while no window has the focus. Quickshell
// 0.3.2 keeps the last window after `activewindowv2>>` with no address (a monitor switched to an
// empty workspace), so the dock drew it as focused. Upstream: quickshell-mirror/quickshell#207;
// once a release clears it there, this file and its lint entry can go.
Singleton {
    id: active

    property bool none: false
    readonly property var toplevel: none ? null : Hyprland.activeToplevel

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name === "activewindowv2")
                active.none = event.data === "";
        }
    }
}
