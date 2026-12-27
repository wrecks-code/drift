import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Widgets
import "kit/motion"
import "kit/qs"
import "kit/qs/hypr.js" as Hypr
import "kit/qs/listkeys.js" as ListKeys
import "kit/qs/monitors.js" as Mon
import "wallpaper.js" as W
import "kit/motion/motion.js" as M

// Workspace overview (Super+Tab): every monitor shows its own existing workspaces as scaled live
// previews. Keyboard on the monitor it was opened on; clicks work on all of them. Open, close and
// the monitor: SurfaceState.
SurfaceState {
    id: root
    // A click on another monitor closes it: on real outputs Hyprland hands that press
    // to no layer holding the keyboard, so the click-outside area alone misses it. With "All
    // monitors" every monitor has its own window and a click there picks a card: not closed then.
    clickAppid: "driftoverview"
    closesOnClickElsewhere: !Config.onAll

    readonly property string font: DriftSettings.font
    readonly property var cfg: Config.motion
    readonly property real dim: Config.dim

    // Index of the picked card on the main monitor: the keys move it, and so does the pointer once
    // it moved (as in the switcher), so one card carries the ring and Enter opens that one.
    property int sel: 0
    // The pointer picks only once it moved: the overview opens under a resting pointer, and the
    // keyboard's pick is the one shown until then.
    readonly property PointerMoves moves: PointerMoves {}
    // The cards' own: a card that zooms or shrinks under a resting pointer takes no pick back from
    // the keys (the window-wide handler above shares no position with it).
    readonly property PointerMoves pickMoves: PointerMoves {}
    property bool pointerLive: false
    onOpening: {
        moves.reset();
        pickMoves.reset();
        pointerLive = false;
    }

    // From hyprctl, not Quickshell's own monitor/workspace objects: those stay mostly empty after a
    // fresh start on this Hyprland.
    property var monitors: ({})
    property var workspaces: []
    property var clients: []
    // session.json's common picture; a monitor may have its own (wallpaperOn).
    readonly property string wallpaper: DriftSession.value("wallpaperPath", "")
    readonly property var connected: Mon.connected(Object.values(monitors))

    function wallpaperOn(name) {
        return W.wallpaperFor(Config.perMonitorWallpaper, m => DriftSession.wallpaperOf(m), wallpaper, connected, name);
    }

    function workspacesOn(name) {
        return workspaces.filter(w => w.monitor === name && w.id > 0).sort((a, b) => a.id - b.id);
    }

    // Tiled first, then floating (least recently focused first, so the last one used is on top),
    // fullscreen last.
    function windowsOn(wsId) {
        const rank = c => c.fullscreen > 0 ? 2 : c.floating ? 1 : 0;
        return clients.filter(c => c.workspace?.id === wsId && Hypr.isRealWindow(c)).sort((a, b) => rank(a) - rank(b) || b.focusHistoryID - a.focusHistoryID);
    }


    function activeOn(name) {
        return monitors[name]?.activeWorkspace?.id ?? -1;
    }

    // Super+Tab: opens once Hyprland's workspaces are read, so no empty card flashes; a second
    // one anywhere closes it.
    function toggleAt(name) {
        if (repeated())
            return;
        if (wanted)
            close("toggle");
        else
            load(name);
    }

    function load(name) {
        screenName = name;
        Hyprland.refreshToplevels();
        openAfterData = true;
        dataProc.run();
    }

    property bool openAfterData: false
    function dataReady() {
        if (!openAfterData)
            return;
        openAfterData = false;
        const list = workspacesOn(screenName);
        sel = Math.max(0, list.findIndex(w => w.id === activeOn(screenName)));
        open(screenName);
    }

    onLeaving: openAfterData = false

    // The workspace switches at once, so its slide plays under the fading overview; a window is
    // focused once the overview has let go of the keyboard (`after`).
    function goWorkspace(id, after) {
        if (id !== activeOn(monitorOf(id)) || monitorOf(id) !== Hypr.focused(Hyprland.focusedMonitor?.name, Object.values(monitors)))
            Hyprland.dispatch(`hl.dsp.focus({ workspace = "${id}" })`);
        closeThen(after ?? null);
    }

    function goWindow(c) {
        const a = c.address;
        goWorkspace(c.workspace.id, () => Hyprland.dispatch(`hl.dsp.focus({ window = "address:0x${AppLookup.bare(a)}" })`));
    }

    // The window the keys act on: the one under the pointer on the main monitor, else the
    // picked card's last-used window.
    property string hoverWin: ""
    function pickedWindow(wsId) {
        const list = windowsOn(wsId);
        return list.find(c => c.address === hoverWin) ?? list.slice().sort((a, b) => a.focusHistoryID - b.focusHistoryID)[0] ?? null;
    }
    // A window to another workspace, the overview stays open; the cards follow Hyprland's events.
    function moveWindow(c, wsId) {
        if (!c || c.workspace?.id === wsId)
            return;
        Hyprland.dispatch(`hl.dsp.window.move({ window = "address:0x${AppLookup.bare(c.address)}", workspace = "${wsId}", follow = false })`);
        refresh.restart();
    }
    function closeWindow(c) {
        if (!c)
            return;
        if (hoverWin === c.address)
            hoverWin = "";
        Hyprland.dispatch(`hl.dsp.window.close({ window = "address:0x${AppLookup.bare(c.address)}" })`);
        refresh.restart();
    }

    function monitorOf(wsId) {
        return workspaces.find(w => w.id === wsId)?.monitor ?? "";
    }


    HyprQuery {
        id: dataProc
        what: ["monitors", "workspaces", "clients"]
        onDone: r => {
            if (r) {
                // The picked workspace, kept picked across the new list if it is still there.
                const picked = root.mapped ? root.workspacesOn(root.screenName)[root.sel]?.id : undefined;
                const mons = {};
                for (const m of r.monitors)
                    mons[m.name] = m;
                // A new array rebuilds nothing: the cards and their windows are keyed.
                root.monitors = mons;
                root.workspaces = r.workspaces;
                root.clients = r.clients;
                if (root.mapped) {
                    // A workspace that went (its last window closed) takes no pick past the end
                    // with it: the pick stays on its workspace, else at its place, clamped.
                    const list = root.workspacesOn(root.screenName);
                    const at = list.findIndex(w => w.id === picked);
                    root.sel = at >= 0 ? at : Math.max(0, Math.min(root.sel, list.length - 1));
                }
            }
            root.dataReady();
        }
    }

    // Windows opening, closing or moving while the overview is open.
    Connections {
        target: Hyprland
        enabled: root.mapped
        function onRawEvent(event) {
            if (!refresh.running)
                refresh.start();
        }
    }
    Timer {
        id: refresh
        interval: 60
        onTriggered: {
            Hyprland.refreshToplevels();
            dataProc.run();
        }
    }
}
