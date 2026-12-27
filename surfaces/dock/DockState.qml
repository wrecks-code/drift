pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Hyprland
import "kit/qs"

// The dock's state, apart from its settings (Config.qml): the pins, who holds the dock up
// over IPC, and a click that waits for the launcher to let go.
Singleton {
    id: root

    // Pins live in their own file, not in the settings store. Changed from the dock's right-click menu.
    property var pinned: []

    StateDir {
        id: stateDir
        part: "dock"
    }

    // Absent until the first pin.
    LiveFile {
        id: pinsFile
        path: stateDir.file("pins.json")
        onRead: text => {
            try {
                root.pinned = JSON.parse(text);
            } catch (e) {
                console.warn("dock: cannot parse pins.json", e);
            }
        }
    }

    function setPinned(list) {
        pinned = list;
        pinsFile.write(JSON.stringify(list, null, 2) + "\n");
    }

    // Who keeps the dock up from outside, over IPC (`qs -c dock ipc call dock hold ...`):
    // { who: { screen, until } }, screen "" = every monitor. The launcher holds it while open,
    // the dock's settings page while that is open. Entries expire, so a client that dies
    // without releasing can't pin the dock up for good.
    property var holds: ({})

    function hold(who, screen, seconds) {
        if (who === "launcher")
            launcherClosing = false;
        const h = Object.assign({}, holds);
        h[who] = { screen: screen, until: Date.now() + seconds * 1000 };
        holds = h;
    }

    function release(who) {
        if (who === "launcher")
            launcherClosing = false;
        if (!(who in holds))
            return;
        const h = Object.assign({}, holds);
        delete h[who];
        holds = h;
    }

    readonly property bool launcherOpen: "launcher" in holds
    // The launcher is fading out: the dock sinks in step with it, but the hold (Overlay layer,
    // pending clicks) lasts until the launcher has unmapped and released it.
    property bool launcherClosing: false

    // A click on the dock while the launcher is open means "this one": close the launcher, then
    // run the click once the launcher has let go of the keyboard (its release arrives after it
    // unmapped). Focusing earlier lost: Hyprland gave focus back to the previous window.
    property var pendingClick: null

    function afterLauncher(action) {
        if (!launcherOpen) {
            action();
            return;
        }
        pendingClick = action;
        clickFallback.restart();
        Hyprland.dispatch('hl.dsp.global("driftlauncher:close")');
    }

    function runPendingClick() {
        const action = pendingClick;
        pendingClick = null;
        clickFallback.stop();
        if (action)
            action();
    }

    onLauncherOpenChanged: {
        if (!launcherOpen)
            Qt.callLater(runPendingClick);
    }

    Timer {
        id: clickFallback
        interval: 1000
        onTriggered: root.runPendingClick()
    }

    function heldOn(name, who) {
        return Object.keys(holds).some(k => (who === undefined || k === who) && (holds[k].screen === "" || holds[k].screen === name));
    }

    // Holds that keep the dock visibly up: the launcher's stops counting once it starts closing.
    function shownBy(name) {
        return Object.keys(holds).some(k => !(k === "launcher" && launcherClosing) && (holds[k].screen === "" || holds[k].screen === name));
    }

    Timer {
        interval: 1000
        repeat: true
        running: Object.keys(root.holds).length > 0
        onTriggered: {
            const now = Date.now();
            for (const k of Object.keys(root.holds))
                if (root.holds[k].until < now)
                    root.release(k);
        }
    }
}
