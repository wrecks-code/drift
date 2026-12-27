import QtQuick
import Quickshell
import Quickshell.Hyprland
import "../../kit/qs"
import "../../kit/qs/settings.js" as DS
import "defaults.js" as D
import "geometry.js" as Geo

// How much room the dock takes at the bottom of a monitor right now: `room(<monitor>)` is
// its height (geometry.js `room`, from drift · Dock's icon size) while it shows there, 0 while it is
// hidden, off or not on that monitor. The dock says when it comes up or goes over Hyprland globals
// (`<appid>:dock-up-<monitor>`, `dock-down-<monitor>`); this asks it once at the start
// (`driftdock:report`). For popups at the bottom edge: the OSD, the notifications.
Scope {
    id: root

    // The listener's own appid, one of geometry.js `roomListeners`.
    required property string appid
    property var up: ({})
    readonly property var conf: DS.read(DriftSettings.store("driftDock"), D.defaults)

    function room(name) {
        return up[name] ? Geo.room(conf.iconSize) : 0;
    }

    function set(name, on) {
        if (!!up[name] === on)
            return;
        const u = Object.assign({}, up);
        u[name] = on;
        up = u;
    }

    Variants {
        model: Quickshell.screens

        Scope {
            id: one
            required property var modelData

            GlobalShortcut {
                appid: root.appid
                name: "dock-up-" + one.modelData.name
                onPressed: root.set(one.modelData.name, true)
            }
            GlobalShortcut {
                appid: root.appid
                name: "dock-down-" + one.modelData.name
                onPressed: root.set(one.modelData.name, false)
            }
        }
    }

    Component.onCompleted: Hyprland.dispatch('hl.dsp.global("driftdock:report")')
}
