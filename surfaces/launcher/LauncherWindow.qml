import QtQuick
import QtQuick.Window
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import "kit/motion"
import "kit/qs"
import "kit/motion/motion.js" as M
import "kit/qs/listkeys.js" as ListKeys

// One screen's launcher window (`l` = the launcher), mapped only on the screen it is open on:
// search pill, most-used row, result list, Landing's side windows and the launch animations.
// Nothing is mapped on the other monitors: a click there closes the search.
PanelWindow {
    id: win
    required property var modelData
    required property var l
    readonly property bool main: modelData === l.targetScreen
    // Tallest the result list may get: from below the search pill (84 + 14 gap + 10 padding)
    // down to the dock, minus the list panel's bottom padding.
    readonly property real listMax: Math.max(200 * l.s, height * (1 - Config.topOffset) - 118 * l.s - Config.dockReserve)

    screen: modelData
    // Landing leaves the bar usable (its exclusive zone: with none the bar could not be right-clicked).
    // Neither mode maps a window on the other screens: an empty one stood over a fullscreen app.
    visible: l.mapped && main
    color: "transparent"
    exclusionMode: l.mode === "landing" ? ExclusionMode.Normal : ExclusionMode.Ignore
    WlrLayershell.namespace: "drift-launcher"
    // Landing is the desktop: on Top, so what opens over it (a bar popout, a notification popup)
    // maps later on the same layer and stacks above it. The search stays on Overlay.
    WlrLayershell.layer: l.mode === "landing" ? WlrLayer.Top : WlrLayer.Overlay
    // Landing: typing goes straight into the search, but a click on a window on another
    // screen takes the keyboard back (Exclusive would keep it here).
    // Passive (landingKeys false) it takes none until the pointer comes over it.
    WlrLayershell.keyboardFocus: !main ? WlrKeyboardFocus.None : l.mode === "landing" ? (l.landingKeys ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None) : WlrKeyboardFocus.Exclusive
    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    // Drift motion (style/speed from the Appearance page), same engine as the dock.
    Appear {
        id: ap
        shown: l.shown
        cfg: Config.motion
        unit: l.s
        onPresentChanged: if (!present && win.main)
            l.finish()
    }

    // The shared darkening (drift · Appearance); Landing is the desktop itself and never darkens.
    Scrim {
        driver: ap
        dim: l.mode === "landing" ? 0 : Config.dim
    }

    // A click outside the search closes it, as Escape does. On another monitor the click comes as
    // binds.lua's `driftlauncher:click-<monitor>` (SurfaceState): on real outputs Hyprland
    // does not hand this window that press; the area still reaches past the window, where a nested
    // Hyprland does. Landing takes the keyboard only on demand: a click elsewhere goes to the window
    // there, and Landing stays.
    // The dock is drawn over the search, but while the search holds the keyboard Hyprland hands
    // this window every press, the dock's too: a click on this monitor is told to the
    // dock, which starts the app under the pointer once the search has let go (Config.afterLauncher).
    function tellDock(areaX, areaY) {
        const x = areaX + outside.x, y = areaY + outside.y;
        if (l.mode === "search" && x >= 0 && y >= 0 && x < win.width && y < win.height)
            l.dockSignal("launcher-click");
    }
    ClickOutside {
        id: outside
        reach: l.mode === "search"
        onPressed: mouse => win.tellDock(mouse.x, mouse.y)
        onClicked: l.close("a click outside")
    }

    Connections {
        target: win.main && l.dockPending ? ap.Window.window : null
        function onFrameSwapped() {
            l.dockPending = false;
            l.holdDock();
        }
    }

    // Keeps the monitor repainting while something moves (motion/KeepAlive.qml): the search all
    // the time it is open (it is open only while used); Landing, open for as long as an empty
    // workspace shows, only while it comes or goes, under the pointer and for a moment after a
    // change of its content.
    KeepAlive {
        id: alive
        visible: win.main
        running: l.mapped && win.main && (l.mode !== "landing" || ap.running || l.launchingId !== "")
        area: win.main ? win.contentItem : null
    }
    Connections {
        target: win.main ? win.l : null
        function onQueryChanged() {
            alive.kick();
        }
        function onSelectedChanged() {
            alive.kick();
        }
        function onFavSelChanged() {
            alive.kick();
        }
        function onFavShownChanged() {
            alive.kick();
        }
        function onItemsChanged() {
            alive.kick();
        }
        function onSideWindowsChanged() {
            alive.kick();
        }
        function onModeChanged() {
            alive.kick();
        }
        function onShownWsChanged() {
            alive.kick();
        }
        function onPullCard() {
            alive.kick();
        }
    }

    // Search pill, most-used row and result list exist only on the monitor the launcher is
    // open on. The other monitors just darken.
    Loader {
        id: cardLoader
        // Named here: inside Card { }, `win` and `ap` would be the card's own properties.
        readonly property var owner: win
        readonly property Appear appear: ap
        anchors.fill: parent
        active: win.main
        sourceComponent: Card {
            l: cardLoader.owner.l
            win: cardLoader.owner
            ap: cardLoader.appear
        }
    }
}
