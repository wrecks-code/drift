import QtQuick
import Quickshell
import Quickshell.Hyprland
import "kit/qs"
import "kit/launch"
import "kit/launch/paste.js" as Paste
import "kit/qs/power.js" as P
import "kit/qs/plain.js" as Plain
import "kit/motion/motion.js" as M
import "kit/qs/listkeys.js" as ListKeys
import "kit/qs/monitors.js" as Mon
import "landing.js" as Landing

// The launcher's state is the surfaces' shared SurfaceState: mapped, shown, the monitor,
// close(how), closeThen(fn), finish(). It adds the mode (search or Landing), the dock handshake
// and the hold of the unmap while a launch animation plays (`holding`).
SurfaceState {
    id: root
    clickAppid: "driftlauncher"
    // Landing stays: a click elsewhere goes to the window there.
    closesOnClickElsewhere: mode === "search"

    // Sizes and counts live in Config.qml (drift · Launcher in the settings app).
    readonly property real s: Config.scale
    readonly property string font: DriftSettings.font
    // Shared look from Appearance (panel colour/opacity, rounding, shadow).
    readonly property color panel: DriftSettings.panel

    // The parts (each its own file): what the query finds, what is remembered between opens,
    // when Landing comes up, and one window per screen.
    readonly property Search search: Search {
        l: root
    }
    readonly property LauncherUsage store: LauncherUsage {
        holding: root.mapped
    }
    readonly property LandingWatch landing: LandingWatch {
        l: root
    }
    readonly property var favorites: search.favorites
    readonly property bool favShown: search.favShown
    readonly property var items: search.items

    signal opened
    // A result row was picked: its icon is redrawn above the fading panel and plays the launch
    // animation there (same as a clicked most-used icon).
    signal launchRow(int index)

    // "search": opened by a Super tap. "landing" (drift · Landing): opened by itself on a workspace
    // without windows: no dim, the other screens stay usable, the keyboard only on
    // demand, and the side screens' windows wait at the edges to be pulled over.
    property string mode: "search"
    // The screen of screenName; before the first open the first one, so its window's content is
    // loaded ahead.
    readonly property var targetScreen: Quickshell.screens.find(s => s.name === screenName) ?? Mon.fallbackScreen(Quickshell.screens)
    property string query: ""
    readonly property string q: query.trim()
    readonly property string ql: q.toLowerCase()
    property int selected: 0
    // An app's own actions: the desktop entry whose actions the list shows instead of the
    // results (Right on an app row that has some, Left or Escape goes back), null for the results.
    property var sub: null
    property int subFrom: 0
    // Empty pill + Up/Down shows what was last picked here; typing hides it again.
    property bool browsing: false
    // Most-used apps on the empty pill (above it, inside it or below it, Config.conf.favoritesStyle).
    // Left/Right picks one; -1 = none picked.
    property int favSel: -1
    property double openedAt: Date.now()
    // The most-used icon that was clicked: it stays and plays its launch animation (FavIcon)
    // while everything else fades; the surface unmaps once that is done.
    property string launchingId: ""
    // The unmap waits for it (SurfaceState: finish() runs once it ends, the guard does not wait).
    holding: launchingId !== ""

    function favMove(d) {
        if (!favShown)
            return false;
        const n = favorites.length;
        browsing = false;
        favSel = ListKeys.wrap(favSel, d, n);
        return true;
    }

    onQlChanged: {
        sub = null;
        selected = 0;
        browsing = false;
        favSel = -1;
    }
    onItemsChanged: if (selected >= items.length)
        selected = 0

    // Monitor geometry by Hyprland id (kit/qs/hypr.js says why not Quickshell's own).
    property var monitors: ({})
    HyprQuery {
        id: monProc
        what: ["monitors", "activewindow"]
        onDone: r => {
            if (!r)
                return;
            root.fromClass = r.activewindow?.class ?? "";
            const out = {};
            for (const m of r.monitors)
                out[m.id] = m;
            root.monitors = out;
        }
    }

    // Opens on monitor `name`, as the search (Super tap) or as Landing (m = "landing").
    function show(name, m) {
        mode = m ?? "search";
        monProc.run();
        // Titles and focus order in lastIpcObject only update on refresh.
        Hyprland.refreshToplevels();
        query = "";
        // Landing: what was last picked is already listed, nothing selected yet.
        browsing = mode === "landing" && Config.landingConf.recentPicks && store.recent.length > 0;
        selected = mode === "landing" ? -1 : 0;
        favSel = -1;
        sub = null;
        store.applyPending();
        openedAt = Date.now();
        pointer.reset();
        dockPending = true;
        // Maps now, shows a frame later; drops a pick still waiting from the last close. The
        // launch animation of that close ends only after: ending it first would let the held
        // unmap run the pick.
        open(name);
        launchingId = "";
        opened();
    }

    // The dock starts sinking now, together with the fade, not after the unmap.
    onLeaving: if (mapped)
        dockSignal("launcher-closing")

    // Closes at once, without the fade or the launch animation (Landing moving to another
    // screen); a pick still waiting runs now.
    function drop() {
        launchingId = "";
        hide();
        finish(true);
    }

    // The dock listens on Hyprland globals (appid driftdock): a socket write, no `qs ipc`
    // process (~17 ms), so both move in the same frame.
    function dockSignal(name) {
        Hyprland.dispatch(`hl.dsp.global("driftdock:${name}")`);
    }

    // Brings the dock up on the launcher's monitor (above the darkening) while the launcher is
    // open. The dock drops the hold by itself after 60 s, so it is refreshed while open.
    // Sent from the main window's first drawn frame, not before mapping: the dock moves up to
    // Overlay on this signal, and a layer surface that maps after it stacks on top and takes the
    // dock's clicks (Landing). Mapped first, the dock's layer switch puts it above.
    property bool dockPending: false
    function holdDock() {
        if (Config.conf.showDock && targetScreen)
            dockSignal("launcher-open-" + targetScreen.name);
    }
    Timer {
        interval: 30000
        repeat: true
        running: root.mapped && root.shown
        onTriggered: root.holdDock()
    }

    // A Super tap on monitor `name` (the global shortcut, IPC toggle through atPointer). Not the
    // base toggleOn: Landing moves to the tapped screen, an open search closes from any screen.
    function tapOn(name) {
        if (repeated())
            return;
        // One line per Super tap in `journalctl --user -u drift-launcher`, to tell a tap that never
        // arrived from one the launcher dropped.
        console.info("launcher: toggle on", name, mapped && shown ? "(close)" : "(open)");
        // Landing is passive: a Super tap on another screen opens the launcher there.
        if (mapped && shown && mode === "landing" && name !== targetScreen?.name) {
            drop();
            openOn(name);
        } else if (mapped && shown)
            close("toggle");
        else
            openOn(name);
    }

    // A Super tap on an empty workspace brings up Landing, not the bare launcher. lastActive is only a hint (kept by the dwell); the fresh read decides.
    property string tapScreen: ""
    function openOn(name) {
        if (!Config.landingConf.showOnEmpty || !landing.lastActive?.[name]?.empty) {
            show(name);
            return;
        }
        tapScreen = name;
        landingTapProc.run();
    }
    HyprQuery {
        id: landingTapProc
        what: root.stateQuery
        onDone: r => {
            const st = root.readState(r);
            const m = st?.mons.find(x => x.name === root.tapScreen);
            if (!m || !root.isEmptyOn(st, m)) {
                root.show(root.tapScreen);
                return;
            }
            root.landOn(m);
            root.landingKeys = true;
            root.setSides(st, m);
            root.show(m.name, "landing");
        }
    }

    // A hover picks a row only once the pointer moved: not where it rests when the launcher opens,
    // nor where the list reflows under it while typing.
    readonly property PointerMoves pointer: PointerMoves {}
    function pointerMoved(p) {
        return pointer.moved(p);
    }

    // The selected row's app actions instead of the results; false when it has none.
    function openSub() {
        const e = items[selected]?.entry;
        if (sub || !e || (e.actions?.length ?? 0) === 0)
            return false;
        subFrom = selected;
        sub = e;
        selected = 0;
        return true;
    }
    // Back to the results, on the app row the actions came from.
    function closeSub() {
        if (!sub)
            return false;
        sub = null;
        selected = Math.min(subFrom, Math.max(0, items.length - 1));
        return true;
    }

    function move(d) {
        favSel = -1;
        if (ql === "" && !browsing) {
            browsing = true;
            selected = 0;
            return;
        }
        if (items.length > 0)
            selected = ListKeys.wrap(selected, d, items.length);
    }

    // Page Up/Down, Home/End: STANDARDS → Behaviour's key table. They stop at the ends.
    function jump(i) {
        favSel = -1;
        browsing = true;
        if (items.length > 0)
            selected = Math.max(0, Math.min(items.length - 1, i));
    }

    // Ctrl+Tab: the first row of the next section (Apps, Files, Settings …), Ctrl+Shift+Tab the
    // one before; the launcher's second axis, as the clipboard's filter.
    function nextSection(d) {
        const starts = [];
        for (let i = 0; i < items.length; i++)
            if (i === 0 || items[i].section !== items[i - 1].section)
                starts.push(i);
        if (starts.length === 0)
            return;
        let at = 0;
        for (let j = 0; j < starts.length; j++)
            if (starts[j] <= selected)
                at = j;
        jump(starts[ListKeys.wrap(at, d, starts.length)]);
    }

    // An app opens on an empty workspace (launchOnEmpty) unless Ctrl is held; the setting
    // "newWorkspace" off swaps the two (one app per workspace is the default).
    function activate(ctrl) {
        const toEmpty = ctrl !== Config.conf.newWorkspace;
        if (ql === "" && !browsing && favSel >= 0) {
            const e = favorites[favSel];
            if (e) {
                store.remember({
                    kind: "app",
                    id: e.id
                });
                launch(e, toEmpty);
                if (Config.conf.favoritesStyle === "above")
                    launchingId = e.id;
                close("pick");
            }
            return;
        }
        const it = items[selected];
        if (!it)
            return;
        if (it.rec)
            store.remember(it.rec);
        launchingId = "row:" + selected;
        // A row that acts only once the keyboard is free (focus, paste, power menu) closes
        // through closeThen() itself.
        it.run(toEmpty);
        launchRow(selected);
        if (wanted)
            close("pick");
    }

    // Own systemd scope per app (kit/launch): started as a child of this service they would die
    // with every restart of it (a running game went with one).
    // The power menu opens once the launcher has let go of the keyboard, on this monitor.
    function openPowerMenu(a) {
        const g = "driftpower:" + P.selectShortcut(a, targetScreen?.name ?? "");
        closeThen(() => Hyprland.dispatch(`hl.dsp.global("${g}")`));
    }

    function spawn(cmd) {
        Launch.app(cmd);
    }

    function launch(e, toEmpty) {
        store.addLaunch(e.id);
        // Landing already sits on an empty workspace (it may be the monitor's persistent base,
        // which drift.launch_workspace counts as busy and would leave).
        if (toEmpty && mode !== "landing")
            launchOnEmpty(e.id);
        else
            Launch.app(e);
    }

    // One of an app's own actions (its desktop entry's [Desktop Action …]): counts as the app.
    function launchAction(e, a, toEmpty) {
        store.addLaunch(e.id);
        if (toEmpty && mode !== "landing")
            launchOnEmpty(Array.from(a.command), e.id);
        else
            Launch.app(Array.from(a.command), e.id);
    }

    // Default launch: switch the launcher's monitor to an empty workspace first, then start the
    // app there. hypr/drift/workspaces.lua picks which (drift.launch_workspace: it owns the per-monitor
    // workspace ranges); the dispatch lands before the app's window does.
    function launchOnEmpty(cmd, name) {
        // Its own jump to an empty workspace must not bring up Landing there.
        landing.suppressUntil = Date.now() + 2000;
        Hyprland.dispatch(`drift.launch_workspace("${targetScreen.name}")`);
        Launch.app(cmd, name);
    }

    // A launch animation ended: the unmap it held runs now (holding turns false).
    function launchDone() {
        launchingId = "";
    }

    // A window picked from the list is focused only once the launcher has let go of the
    // keyboard; hl.dsp.focus also switches to its workspace (wayland.activate() did nothing).
    function focusLater(t) {
        closeThen(() => {
            const a = String(t.address);
            Hyprland.dispatch(`hl.dsp.focus({ window = "address:${a.startsWith("0x") ? a : "0x" + a}" })`);
            // The pointer follows: centre of that window's monitor. Explicit move,
            // cursor.no_warps (Settings → Keyboard & Mouse), when on, holds for everything else.
            const m = root.monitors[Plain.copy(t, "lastIpcObject")?.monitor];
            if (m && m.width > 0) {
                const cx = Math.round(m.x + m.width / m.scale / 2);
                const cy = Math.round(m.y + m.height / m.scale / 2);
                Hyprland.dispatch(`hl.dsp.cursor.move({ x = ${cx}, y = ${cy} })`);
            }
        });
    }
    // A picked emoji, likewise: pasted into the window you came from (Landing has none, so it is
    // only copied there). `fromClass`: terminals paste with other keys.
    function pasteLater(text) {
        const into = mode !== "landing";
        closeThen(() => Launch.app(Paste.textCommand(text, into, Paste.isTerminal(root.fromClass)), "clipboard"));
    }
    property string fromClass: ""

    // The window is gone (after the fade and any launch animation; at once on drop()).
    onFinished: {
        launchingId = "";
        dockPending = false;
        store.applyPending();
        // Only now: the dock waits for this release before focusing a window clicked on it,
        // since Hyprland won't move focus while the launcher holds the keyboard.
        dockSignal("launcher-release");
    }

    // ---- Landing (drift · Landing): the launcher on an empty workspace -------------------------
    // LandingWatch.qml decides when it comes up; this holds what it shows.
    property int landingWs: -1
    // Its name as Hyprland's events carry it ("mail" for 221 once renamed; the id when not).
    property string landingWsName: ""
    // Landing sits on monitor m's shown workspace: id and name from Hyprland's JSON.
    function landOn(m) {
        landingWs = m.activeWorkspace?.id ?? -1;
        landingWsName = m.activeWorkspace?.name ?? String(landingWs);
    }
    property var sideWindows: ({
            left: [],
            right: []
        })
    // Monitor id -> workspace it shows: the cards' "on screen now" frame, kept live while up.
    property var shownWs: ({})
    // Opened because a screen you aren't on lost its last window (you dragged it away): the view
    // must not take the keyboard from that window. It asks for it once the pointer is over it.
    property bool landingKeys: true
    signal pullCard(var item, var client)


    readonly property var stateQuery: ["monitors", "clients"]
    // Decisions live in landing.js (unit-tested); these act on them.
    function readState(r) {
        const st = Landing.readState(r);
        if (r && !st)
            console.warn("launcher: hyprctl monitors/clients not in the expected shape");
        return st;
    }
    function isEmptyOn(st, m) {
        return Landing.isEmptyOn(st, m);
    }
    function setSides(st, m) {
        sideWindows = Landing.sides(st, m, Config.landingConf.sideScreens, Config.landingConf.order, Config.landingWindowCount);
        shownWs = Landing.shownWs(st);
    }

    function pull(c, item) {
        if (!shown || mode !== "landing")
            return;
        // Moved here at once, focused once the view has let go.
        const bare = AppLookup.bare(c.address);
        Hyprland.dispatch(`hl.dsp.window.move({ window = "address:0x${bare}", workspace = "${landingWs}", follow = false })`);
        if (item && !M.reduced(Config.motion)) {
            launchingId = "pull";
            pullCard(item, c);
        }
        closeThen(() => Hyprland.dispatch(`hl.dsp.focus({ window = "address:0x${bare}" })`));
    }
}
