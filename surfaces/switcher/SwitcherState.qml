import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Widgets
import "kit"
import "kit/motion"
import "kit/qs"
import "kit/motion/motion.js" as M
import "kit/qs/hypr.js" as Hypr
import "kit/qs/listkeys.js" as ListKeys
import "fit.js" as Fit

// drift · Switcher (Alt+Tab): windows in most-recently-used order with live previews, on the
// monitor under the pointer. Tab / Shift+Tab (or the arrow keys) step while Alt is held,
// releasing Alt switches. The panel only appears once Alt is held past holdMs: a quick Alt+Tab
// jumps straight back to the previous window and never shows it. Escape or a click outside
// cancels; a click on a window picks it. Open, close and the monitor: SurfaceState.
SurfaceState {
    id: root
    clickAppid: "driftswitcher"

    readonly property var cfg: Config.motion
    readonly property string font: DriftSettings.font

    property var windows: []
    property int sel: 0
    // The panel opens under a resting pointer: a hover picks a window only once the pointer moved,
    // so releasing Alt still takes Tab's pick.
    readonly property PointerMoves moves: PointerMoves {}
    onOpening: moves.reset()

    // Presses that arrive while the window list is still being read (Alt+Tab+Tab typed fast).
    property bool loading: false
    property int pendingSteps: 0
    property bool commitPending: false
    // List read, panel not shown yet: waiting to see whether this is a tap or a hold.
    property bool armed: false
    readonly property int holdMs: 200
    // From the first Tab until it is clear whether this is a tap or a hold, the switcher holds
    // the keyboard with an invisible window, so it sees Alt go up itself (as on Windows).
    // Hyprland's Alt-release bind alone missed some quick taps and the panel then opened.
    readonly property bool grab: loading || armed
    property var pendingAct: null


    function step(name, dir) {
        if (mapped && shown) {
            if (windows.length > 0)
                sel = ListKeys.wrap(sel, dir, windows.length);
            return;
        }
        if (armed) {
            // A second Tab before the hold time: this is browsing, show the panel now.
            if (windows.length > 0)
                sel = ListKeys.wrap(sel, dir, windows.length);
            show();
            return;
        }
        if (loading) {
            pendingSteps += dir;
            return;
        }
        screenName = name;
        pendingSteps = dir;
        commitPending = false;
        loading = true;
        Hyprland.refreshToplevels();
        dataProc.run();
    }

    // The windows to show from Hyprland's clients: real ones, on this monitor with that scope, most
    // recently used first (focusHistoryID 0 = the focused window, 1 = the one before it, …).
    function listFrom(mon, clients) {
        let list = clients.filter(Hypr.isRealWindow);
        if (Config.conf.scope === "monitor" && mon)
            list = list.filter(c => c.monitor === mon.id);
        list.sort((a, b) => a.focusHistoryID - b.focusHistoryID);
        return list;
    }

    function dataReady(monitors, clients) {
        loading = false;
        const mon = monitors.find(m => m.name === screenName);
        const list = listFrom(mon, clients);
        windows = list;
        // Nothing else on this monitor: go to an empty workspace instead (drift.switcher_empty in
        // hypr/drift/workspaces.lua picks which), and the next Alt+Tab comes back to the lone window. Right away, no panel.
        const activeWs = mon?.activeWorkspace?.id;
        const onMon = mon ? clients.filter(c => Hypr.isRealWindow(c) && c.monitor === mon.id) : [];
        const others = onMon.filter(c => c.workspace.id !== activeWs);
        const here = onMon.filter(c => c.workspace.id === activeWs);
        if (mon && others.length === 0 && here.length === 1) {
            commitPending = false;
            pendingSteps = 0;
            const name = mon.name;
            after(() => Hyprland.dispatch(`drift.switcher_empty("${name}")`));
            return;
        }
        if (list.length === 0) {
            commitPending = false;
            return;
        }
        sel = ListKeys.wrap(0, pendingSteps, list.length);
        pendingSteps = 0;
        if (commitPending) {
            // Alt was already released: switch without showing anything.
            commitPending = false;
            const addr = list[sel].address;
            after(() => focusAddress(addr));
            return;
        }
        armed = true;
        holdTimer.restart();
    }

    function show() {
        holdTimer.stop();
        armed = false;
        open(screenName);
    }

    function commit() {
        if (loading) {
            commitPending = true;
            return;
        }
        if (armed) {
            // Released before the hold time: switch without ever showing the panel.
            holdTimer.stop();
            armed = false;
            const w = windows[sel];
            if (w)
                after(() => focusAddress(w.address));
            return;
        }
        if (!mapped || !shown)
            return;
        const w = windows[sel];
        // Leaving drops the keyboard grab (keyboardFocus follows `shown`), then focus moves.
        hide();
        if (w)
            after(() => focusAddress(w.address));
    }

    // The mouse button's release: a tap switches like commit(), but after a hold the panel
    // stays open to pick from with a click.
    function release() {
        if (loading || armed)
            commit();
    }

    // Escape, a click outside: nothing switches.
    onLeaving: {
        holdTimer.stop();
        armed = false;
        loading = false;
        commitPending = false;
    }

    // The invisible grab ends on its own: hyprctl that never answers, or Alt's release lost, must not
    // leave a window that eats every key and click with nothing on screen.
    Timer {
        interval: 1500
        running: root.grab
        onTriggered: {
            console.warn("switcher: no window list or Alt release within 1.5 s; the keyboard is let go");
            root.close("grab timeout");
        }
    }

    // Act once the keyboard grab is gone, or Hyprland hands focus back to the old window.
    function after(fn) {
        pendingAct = fn;
        focusTimer.restart();
    }

    function focusAddress(addr) {
        Hyprland.dispatch(`hl.dsp.focus({ window = "address:0x${AppLookup.bare(addr)}" })`);
    }

    // Hold threshold, not an animation.
    Timer {
        id: holdTimer
        interval: root.holdMs
        onTriggered: if (root.armed)
            root.show()
    }

    Timer {
        id: focusTimer
        interval: 30
        onTriggered: {
            const fn = root.pendingAct;
            root.pendingAct = null;
            if (fn)
                fn();
        }
    }

    // While the panel is up, windows opening and closing change the list: the picked window
    // stays picked while it is there, else the pick stays at its place (the neighbour moves in).
    function relisted(monitors, clients) {
        if (!mapped || !shown)
            return;
        const list = listFrom(monitors.find(m => m.name === screenName), clients);
        const picked = windows[sel]?.address;
        const at = list.findIndex(w => w.address === picked);
        windows = list;
        if (list.length === 0)
            close("no windows");
        else
            sel = at >= 0 ? at : Math.min(sel, list.length - 1);
    }
    Connections {
        target: Hyprland
        enabled: root.mapped && root.shown
        function onRawEvent(event) {
            if (["openwindow", "closewindow", "movewindowv2"].includes(event.name) && !relist.running)
                relist.start();
        }
    }
    // A burst of events (a window and its dialog) is one read.
    Timer {
        id: relist
        interval: 60
        onTriggered: liveProc.run()
    }
    HyprQuery {
        id: liveProc
        what: ["monitors", "clients"]
        onDone: r => {
            if (r)
                root.relisted(r.monitors, r.clients);
        }
    }

    HyprQuery {
        id: dataProc
        what: ["monitors", "clients"]
        onDone: r => {
            if (r)
                root.dataReady(r.monitors, r.clients);
            else
                root.loading = false;
        }
    }
}
