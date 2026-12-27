import QtQuick
import Quickshell
import Quickshell.Hyprland
import "../kit/qs"
import "../kit/launch"
import "../kit/bar/layout.js" as Layout
import "../kit/qs/settings.js" as DS
import qs
import qs.notifications

// One monitor's bar, without its window (tests load it as it is): the strip, the three zones of
// items as Config lays them out, and which popout is open. The centre: Time in the centre zone
// puts its colon on the exact screen centre wherever it is in that zone, whatever else is there;
// without it (or while it is hidden) the middle of the centre zone is the screen centre. The left
// and right zones get the room up to the centre zone, a spacing away from it; they are measured
// here and nowhere else. On a narrow bar its two halves fold their widgets (`refit`).
Item {
    id: root

    property var screen: null
    // The strip's background opacity: the bar's own, or the auto-hide one (BarWindow).
    property real backgroundOpacity: Config.opacity
    // The open popout: { key, anchor, title, width, content, … } or null.
    property var popout: null
    // The centre x of the open popout's anchor on the strip, kept current while the bar moves (a
    // neighbour grows, a pill folds): the popout follows its pill. Every x on the way up counts.
    readonly property real popoutCx: {
        const a = popout?.anchor;
        if (!a)
            return 0;
        let x = a.width / 2;
        for (let i = a; i && i !== root; i = i.parent)
            x += i.x;
        return x;
    }

    readonly property alias background: bg
    readonly property var sections: [left, center, right]
    readonly property bool moving: sections.some(r => Array.from(r.children).some(c => c.moving ?? false))

    // Narrow bars (docs/WIDGETS.md, "Narrow bars"): each half of the bar, from the screen centre to
    // one end of the strip, against the room it has. `fit` is the measure (Layout.halves for the
    // order), the halves' levels say how many of their steps (fold, then drop) are taken. A step
    // forward is taken at once (Qt.callLater, once per frame); back only once nothing moved for
    // `settleMs`, so a widget that grows in folds its neighbours while it grows, and nothing
    // unfolds on a width caught mid-motion.
    property int leftLevel: 0
    property int rightLevel: 0
    readonly property int settleMs: 500
    readonly property var fit: {
        const [l, c, r] = sections;
        const folds = s => s.cells.filter(x => x.slotId !== undefined && x.foldable);
        const pivot = c.pivotItem;
        const centre = folds(c).concat(pivot ? [pivot] : []).sort((a, b) => a.cellIndex - b.cellIndex);
        const order = Layout.halves({ left: folds(l), center: centre, right: folds(r) }, pivot ? centre.indexOf(pivot) : -1);
        const item = h => h.map(o => ({
                    slot: o.item,
                    weight: o.weight,
                    present: o.item.present,
                    canFold: o.item.stored.display !== "compact",
                    state: o.item.dropped ? 2 : o.item.folded ? 1 : 0,
                    cur: o.item.implicitWidth,
                    nat: o.item.natWidth,
                    short: o.item.shortWidth,
                    full: o.item.fullForm
                }));
        const side = s => s.least > 0 ? s.least + Config.groupGap : 0;
        return {
            left: { need: side(l) + c.pivot, room: root.width / 2 - l.x, items: item(order.left) },
            right: { need: side(r) + c.implicitWidth - c.pivot, room: bg.x + bg.width - BarLook.innerPadding - root.width / 2, items: item(order.right) }
        };
    }
    // While the bar is unmapped under a fullscreen window and for a moment after it maps again,
    // the widgets get a look whose motion lands at once: whatever changed meanwhile (the title,
    // a fold, the weather) is simply there, nothing bounces in (Title, Weather and Performance
    // came in again after leaving a fullscreen game).
    property bool calm: false
    readonly property var look: calm ? BarLook.calmLook : BarLook.look

    function refit(settled) {
        // Unmapped (a fullscreen window) and mapped again, the window is 0 px wide until the
        // compositor's configure: no room there would fold every foldable pill, which then unfolds
        // with the motion (Title and Weather came in again after leaving a fullscreen app).
        if (root.width <= 0)
            return;
        const f = fit;
        // A short form not seen yet counts as an icon alone in its pill.
        const guess = Config.pillGap + 2 * BarLook.look.pillPadding + BarLook.look.iconSize;
        leftLevel = Layout.fit(f.left, leftLevel, settled, guess);
        rightLevel = Layout.fit(f.right, rightLevel, settled, guess);
        // A centre item without Time is in both halves: the further step of the two counts.
        const state = new Map();
        for (const [h, level] of [[f.left, leftLevel], [f.right, rightLevel]])
            h.items.forEach((it, i) => state.set(it.slot, Math.max(state.get(it.slot) ?? 0, Layout.stateAt(h.items, i, level))));
        for (const s of sections)
            for (const c of s.cells) {
                if (c.slotId === undefined)
                    continue;
                const v = state.get(c) ?? 0;
                c.folded = v >= 1;
                c.dropped = v === 2;
            }
    }
    onFitChanged: {
        Qt.callLater(refit, false);
        settle.restart();
    }
    Timer {
        id: settle
        interval: root.settleMs
        onTriggered: {
            if (root.sections.some(s => s.cells.some(c => c.playing ?? false)))
                restart();
            else
                root.refit(true);
        }
    }

    function togglePopout(p) {
        if (popout && popout.key === p.key) {
            popout = null;
            return;
        }
        // Opening again drops what waited for the last one to leave.
        waiting = [];
        popout = p;
    }
    function closePopout() {
        popout = null;
    }

    // Starting an app from a popout (STANDARDS → Behaviour): the popout closes first and lets go of
    // the keyboard, then the app starts, so Hyprland gives the keyboard to the app rather than back
    // to the old window. `popoutMapped` is the popout's window on screen (PopoutLayer sets it, and
    // calls popoutLeft() once it is gone); without it (no popout window: tests) it runs at once.
    // `start` is how the bar starts a program, in its own scope (Launch.app), so a restart of the
    // bar leaves it open; tests put a recorder there.
    property var start: (cmd, name) => Launch.app(cmd, name)
    // How the bar talks to Hyprland (a socket write); tests put a recorder there.
    property var dispatch: cmd => Hyprland.dispatch(cmd)
    // The wheel over an empty part of the strip: the next (down) or previous (up) workspace of this
    // bar's monitor, hypr/drift/workspaces.lua's drift.workspace_step. A mouse wheel notch is 120;
    // a touchpad sends many small steps, so they add up to a notch, and one notch is one step.
    property real wheelRest: 0
    property string monitorName: screen?.name ?? ""
    function wheel(delta) {
        if (!Config.conf.scrollWorkspaces || monitorName === "")
            return;
        wheelRest += delta;
        while (Math.abs(wheelRest) >= 120) {
            const dir = wheelRest > 0 ? -1 : 1;
            wheelRest -= wheelRest > 0 ? 120 : -120;
            dispatch(`drift.workspace_step("${monitorName}", ${dir})`);
        }
    }
    property bool popoutMapped: false
    property var waiting: []
    function afterClose(fn) {
        closePopout();
        if (!popoutMapped) {
            fn();
            return;
        }
        waiting = waiting.concat([fn]);
        leaveGuard.restart();
    }
    function launch(cmd, name) {
        afterClose(() => root.start(cmd, name));
    }
    function popoutLeft() {
        leaveGuard.stop();
        const fns = waiting;
        waiting = [];
        fns.forEach(fn => fn());
    }
    // The popout window never said it left (its animation stalled): what waits runs anyway.
    Timer {
        id: leaveGuard
        interval: 1000
        onTriggered: root.popoutLeft()
    }
    // A widget's popout by its id (IPC `bar popout <id>`); "notifications" is the list (Super+N).
    function togglePopoutOf(id) {
        if (id === "notifications")
            return toggleNotifications();
        for (const s of sections) {
            const c = Array.from(s.children).find(c => c.visible && c.slotId === id);
            if (c)
                return c.openPopout();
        }
        console.warn("bar: no widget " + id + " to open");
    }
    // Super+N: the list under the widget that shows it (declares `notificationList`: the bell), or
    // under the right end without one (the same heading, Clear all included).
    function toggleNotifications() {
        for (const s of sections) {
            const c = Array.from(s.children).find(c => c.visible && c.pill?.notificationList === true);
            if (c) {
                c.openPopout();
                return;
            }
        }
        togglePopout({
            key: "notifications",
            anchor: right,
            title: "Notifications",
            width: Sizes.popoutWide,
            actions: NotifLink.listActions,
            content: centreComp
        });
    }
    // How many cards the list is tall: the setting the widget part names in its part.json
    // `notificationList` (the bell's `listShown`), also without that widget in the bar; 0
    // until the parts are read.
    readonly property int listShown: {
        const p = Parts.list.find(p => p.notificationList);
        return p ? DS.read(DriftSettings.store(p.store), p.defaults)[p.notificationList] : 0;
    }
    Component {
        id: centreComp
        NotifCentre {
            strip: root
            shownAtOnce: root.listShown
        }
    }

    // The bar's own widgets: no part of their own, Settings → Bar is their page.
    readonly property var own: ({
            workspaces: { url: Qt.resolvedUrl("WorkspaceDots.qml"), store: "", defaults: {}, name: "Workspaces" },
            tray: { url: Qt.resolvedUrl("Tray.qml"), store: "", defaults: {}, name: "Tray" }
        })
    // What the bar knows of a widget id: { url, store, defaults, name, popoutWidth, builtin,
    // exceptions (part.json's, docs/WIDGETS.md) } for one of its own, a widget part (kit/qs/Parts)
    // or a drop-in (UserWidgets); null for an id it doesn't know.
    function widget(id) {
        if (own[id])
            return own[id];
        const p = Parts.list.find(p => p.id === id && p.widget);
        if (p)
            return { url: p.widgetUrl, store: p.store, defaults: p.defaults, name: p.name, builtin: true, exceptions: p.exceptions ?? {}, settingsPage: p.settingsPage ?? "" };
        const w = UserWidgets.find(id);
        return w ? { url: w.url, store: w.storeId, defaults: w.defaults, name: w.name, popoutWidth: w.popoutWidth } : null;
    }

    // Right-click on a widget opens its page in drift · Settings (`drift settings`, which starts
    // the app or switches the open one): a part's page by its store id, a drop-in's
    // "widget:<folder>"; the workspaces, the tray and the empty strip open the bar's own page.
    function settingsPage(id) {
        const w = widget(id);
        return w?.settingsPage || w?.store || "driftBar";
    }
    // Opens a settings page by its own id (a store id such as "driftSound"), for a caller that
    // is not a widget: Quick Settings' Wi-Fi, Bluetooth and Sound buttons.
    function openPage(page) {
        launch([Paths.tool("drift"), "settings", page], "settings");
    }
    function openSettings(id) {
        openPage(settingsPage(id));
    }

    implicitHeight: BarLook.gap + BarLook.thickness

    Rectangle {
        id: bg
        x: BarLook.gap
        y: BarLook.gap
        width: root.width - 2 * BarLook.gap
        height: BarLook.thickness
        radius: BarLook.radius
        color: Qt.alpha(BarLook.background, root.backgroundOpacity)

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: mouse => mouse.button === Qt.RightButton ? root.openSettings("") : root.closePopout()
            // Behind the widgets: the ones with their own wheel (the tray, sliders) keep it.
            onWheel: wheel => root.wheel(wheel.angleDelta.y)
        }
    }

    Section {
        id: left
        strip: root
        y: bg.y + Math.round((bg.height - BarLook.pillHeight) / 2)
        ids: Config.left
        x: bg.x + BarLook.innerPadding
        room: center.x - Config.groupGap - x
    }

    Section {
        id: right
        strip: root
        y: bg.y + Math.round((bg.height - BarLook.pillHeight) / 2)
        ids: Config.right
        x: bg.x + bg.width - BarLook.innerPadding - width
        room: bg.x + bg.width - BarLook.innerPadding - (center.x + center.width) - Config.groupGap
        atEnd: true
    }

    Section {
        id: center
        strip: root
        y: bg.y + Math.round((bg.height - BarLook.pillHeight) / 2)
        ids: Config.center
        // The point of the row that goes on the screen centre: the middle of the pill that declares
        // `barCentre` (Time's, centred on its colon). Its width is fractional (text): its own centre,
        // not its slot's rounded one, so the colon lands on the screen centre to the nearest pixel at
        // every size and spacing.
        readonly property Item pivotItem: Array.from(children).find(c => c.visible && c.pill?.barCentre === true) ?? null
        readonly property real pivot: {
            const c = pivotItem;
            return c ? c.x + c.leadNow + Math.round(c.pad * c.reveal) + c.pill.implicitWidth / 2 : width / 2;
        }
        x: Math.round(root.width / 2 - pivot)
    }
}
