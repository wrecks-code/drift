import QtQuick
import Quickshell
import Quickshell.Hyprland

// What an Overlay's owner holds, shared by SurfaceState (a surface) and PromptQueue (a prompt):
// whether the window is mapped and the panel shown, its monitor, windowOn() for Overlay, and the
// guard that unmaps a window whose panel left but whose leave animation never called finish()
// (stalled frames): a window left mapped would catch every click on its monitor. The owner adds
// finish() and close(); it starts the guard with leftPanel() and stops it in finish(), and takes
// `unmapDue` as "finish now". It watches the monitors: when the one it is mapped on goes away
// (undocking, the lid, a dock that renames its outputs) `screenGone` comes, and the owner closes or
// moves; a window left mapped would come back with that monitor and take the keyboard.
Scope {
    id: owner

    property bool mapped: false
    property bool shown: false
    property string screenName: ""
    // How long the window may stay mapped after the panel left.
    property int unmapMs: 2000
    // The monitors there are (the tests set their own).
    property var screenNames: Quickshell.screens.map(s => s.name)
    readonly property bool present: screenName !== "" && screenNames.includes(screenName)
    // Its monitor was there while mapped: only one that goes away counts, not a name never seen.
    property bool seenOn: false
    readonly property bool lost: mapped && seenOn && !present
    onMappedChanged: seenOn = mapped && present
    onScreenNameChanged: seenOn = mapped && present
    onPresentChanged: if (present && mapped)
        seenOn = true

    signal unmapDue
    // Mapped on a monitor that is gone.
    signal screenGone

    onLostChanged: if (lost)
        Qt.callLater(() => {
            if (owner.lost)
                owner.screenGone();
        })

    // Where to move to when the monitor is gone: Hyprland's focused one if it is there, else the first.
    function fallbackScreen() {
        const f = Hyprland.focusedMonitor?.name ?? "";
        return screenNames.includes(f) ? f : (screenNames[0] ?? "");
    }

    // Whether the owner has a window on monitor `name`: the panel's monitor while mapped, no
    // other one (a window there stood over a fullscreen app; a click there reaches the
    // panel's window anyway, Overlay).
    function windowOn(name) {
        return name === screenName && mapped;
    }

    function leftPanel() {
        unmapGuard.restart();
    }
    function stopGuard() {
        unmapGuard.stop();
    }

    Timer {
        id: unmapGuard
        interval: owner.unmapMs
        onTriggered: owner.unmapDue()
    }
}
