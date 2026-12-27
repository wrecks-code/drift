pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

// Keep awake in the Drift bar (its tile and coffee icon in Quick Settings): while it is
// on, one `systemd-inhibit --what=idle` holds hypridle (drift-idle) back, so the screens stay on and
// the machine doesn't suspend. It ends with the bar or the session. drift · OSD shows
// the switch.
Singleton {
    id: root

    property bool on: false
    readonly property bool holding: inhibit.running

    function toggle() {
        on = !on;
    }

    onOnChanged: Hyprland.dispatch(`hl.dsp.global("driftosd:awake-${on ? "on" : "off"}")`)

    Process {
        id: inhibit
        running: root.on
        command: ["systemd-inhibit", "--what=idle", "--who=Drift", "--why=Keep awake (Quick Settings)", "--mode=block", "sleep", "infinity"]
        // Ended from outside: the tile says so.
        onExited: root.on = false
    }
}
