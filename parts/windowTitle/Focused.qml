import QtQuick
import Quickshell.Hyprland
import "../../kit/qs"
import "../../kit/motion"
import "../../kit/qs/plain.js" as Plain

// drift · Window Title's data: the window a monitor's bar names (the focused one, else the one
// last focused on that monitor's workspace), its app and title. Host-free; `apps` resolves app
// names and icons (`app(appId)` → { name, icon }, AppInfo (kit/qs) in the Drift bar). `hypr`
// is Hyprland's own { monitors, clients } (HyprQuery in Widget.qml, asked again on `wanted()`):
// where Quickshell's objects miss a workspace or a window, they come from there.
Item {
    id: root

    property var conf: ({})
    property var screen: null
    property var apps: null

    readonly property var monitor: screen ? Hyprland.monitorFor(screen) : null
    property var workspace: monitor?.activeWorkspace ?? null
    property var allToplevels: Hyprland.toplevels?.values || []
    property var hypr: null
    property string monitorName: monitor?.name ?? screen?.name ?? ""
    readonly property var hyprClients: hypr?.clients ?? []
    // Hyprland's events after which `hypr` is asked again.
    signal wanted()

    // Quickshell's addresses have no 0x, Hyprland's JSON has: compared bare.
    function clientOf(t) {
        const a = AppLookup.bare(t?.address);
        return a ? (hyprClients.find(c => AppLookup.bare(c.address) === a) ?? null) : null;
    }
    // Hyprland's JSON of a window: Quickshell's copy, else the one from `hypr`. A toplevel
    // Quickshell made from an activewindowv2 event alone has neither title nor workspace.
    function ipcOf(t) {
        const own = Plain.copy(t, "lastIpcObject");
        return own && own.address ? own : (clientOf(t) ?? own ?? {});
    }

    // workspace name -> address of the last window focused there. By name: Quickshell's
    // workspace ids can all be -1 (kit/qs/hypr.js); Hyprland's names are unique.
    property var lastByWs: ({})
    property int rev: 0

    readonly property var shownWindow: {
        rev;
        const ws = root.workspace;
        // Quickshell can lose a monitor's workspace for good (a focusedmon for a workspace it has
        // not tracked sets it to null): then Hyprland's own answer names it.
        const wsName = ws?.name || ((hypr?.monitors ?? []).find(m => m.name === monitorName)?.activeWorkspace?.name ?? "");
        if (!wsName)
            return null;
        // A workspace Quickshell has not tracked (windows opened before it knew the workspace)
        // has no toplevels: take them from the global list by the workspace's name, else
        // from Hyprland's clients (a window whose openwindow came for an untracked workspace is
        // never put on one), as Quickshell's toplevel where it has one. A window's own
        // workspace goes first: its lastIpcObject keeps the workspace it opened on after a move
        //, so a window that left would still be named by the workspace it left.
        const all = Array.from(allToplevels);
        let own = Array.from(ws?.toplevels?.values || []);
        if (!own.length)
            own = all.filter(t => (t.workspace?.name ?? clientOf(t)?.workspace?.name ?? Plain.copy(t, "lastIpcObject")?.workspace?.name) === wsName);
        if (!own.length)
            own = hyprClients.filter(c => c.workspace?.name === wsName && c.mapped !== false && !c.hidden).map(c => all.find(t => AppLookup.bare(t.address) === AppLookup.bare(c.address)) ?? {
                    address: AppLookup.bare(c.address),
                    title: c.title ?? "",
                    lastIpcObject: c
                });
        const wins = own.filter(t => !(ipcOf(t).tags ?? []).some(g => g.replace(/\*$/, "") === "drift-skip"));
        if (!wins.length)
            return null;
        const active = ActiveWindow.toplevel;
        if (active && wins.includes(active))
            return active;
        const addr = lastByWs[wsName];
        const remembered = wins.find(t => AppLookup.bare(t.address) === addr);
        if (remembered)
            return remembered;
        let best = null;
        for (const t of wins) {
            const h = ipcOf(t).focusHistoryID;
            if (h === undefined)
                continue;
            if (!best || h < ipcOf(best).focusHistoryID)
                best = t;
        }
        return best || wins[0];
    }

    readonly property bool isActive: !!shownWindow && shownWindow === ActiveWindow.toplevel && Hyprland.focusedMonitor === monitor

    // App and title are held while the widget animates out (empty workspace), so it leaves with
    // its content instead of an empty pill.
    readonly property string liveAppId: shownWindow?.wayland?.appId || ipcOf(shownWindow).class || ""
    readonly property Held heldApp: Held {
        value: root.liveAppId
        when: !!root.shownWindow
    }
    readonly property Held heldTitle: Held {
        value: root.liveTitle
        when: !!root.shownWindow
    }
    property string appId: heldApp.kept ?? ""
    property string title: heldTitle.kept ?? ""

    readonly property var app: appId && apps ? apps.app(appId) : ({ name: "", icon: "" })
    readonly property string appName: app.name
    readonly property string iconSource: app.icon
    readonly property string windowTitle: {
        const t = shownWindow?.title || ipcOf(shownWindow).title || "";
        const name = appName;
        if (!t)
            return name;
        if (name && t !== name && t.endsWith(name))
            return t.substring(0, t.length - name.length).replace(/ (-|—|–) $/, "") || name;
        return t;
    }
    readonly property string liveTitle: {
        if (conf.titleMode === "app")
            return appName || windowTitle;
        if (conf.titleMode === "appTitle" && appName && windowTitle !== appName)
            return appName + " — " + windowTitle;
        return windowTitle;
    }

    function remember() {
        const t = ActiveWindow.toplevel;
        const name = t?.workspace?.name || clientOf(t)?.workspace?.name;
        if (!name)
            return;
        const m = Object.assign({}, lastByWs);
        m[name] = AppLookup.bare(t.address);
        lastByWs = m;
    }

    function activate() {
        const w = shownWindow;
        if (w?.wayland)
            w.wayland.activate();
        else if (w?.address)
            Hyprland.dispatch(`hl.dsp.focus({ window = "address:0x${AppLookup.bare(w.address)}" })`);
    }

    Connections {
        target: Hyprland
        function onActiveToplevelChanged() {
            root.remember();
        }
        function onRawEvent(event) {
            if (["openwindow", "closewindow", "movewindowv2", "workspacev2", "focusedmonv2", "moveworkspacev2"].includes(event.name)) {
                root.rev++;
                root.wanted();
            } else if (event.name === "windowtitlev2" && root.shownWindow && !root.shownWindow.title) {
                // A title only Hyprland's answer has: ask again so it follows.
                root.wanted();
            }
        }
    }

    Component.onCompleted: {
        Hyprland.refreshToplevels();
        remember();
    }
}
