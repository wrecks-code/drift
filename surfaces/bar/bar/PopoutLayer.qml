import QtQuick
import Quickshell
import Quickshell.Wayland
import "../kit/motion"
import "../kit/motion/motion.js" as M
import "../kit/qs"
import qs

// The popouts of one monitor's bar: a transparent window over the screen below the bar while one
// is open, the card under the pill that opened it. A click outside closes it; the bar
// stays clickable, its pills switch or close the popout themselves. The card drops in with the
// Drift motion and leaves on one timeline, its content frozen while it goes.
PanelWindow {
    id: win

    required property var strip
    // What the card shows: the strip's popout, kept while it leaves; and where: the centre of its
    // pill, following it while the bar moves, kept while it leaves.
    property var current: null
    property real cx: 0
    // Mapped and shown, and the guard that unmaps a window whose card left but whose leave
    // animation never ended, are OverlayOwner's (a layer left mapped takes every click
    // below the bar on its monitor).
    readonly property alias mapped: owner.mapped
    readonly property alias shown: owner.shown
    OverlayOwner {
        id: owner
        onUnmapDue: win.unmap()
    }
    // The card was in since the window mapped: its leave animation will unmap it.
    property bool seen: false
    property int generation: 0

    // The strip waits for the window to be gone before it starts an app from the popout
    // (BarStrip.launch): only then has the keyboard gone back.
    Binding {
        target: win.strip
        property: "popoutMapped"
        value: win.mapped
    }
    onMappedChanged: if (!mapped)
        win.strip.popoutLeft()

    // From one pill's popout straight to another's (or the same one at another width), the card
    // slides over; while it follows its moving pill it moves with it, no animation trailing behind.
    // Whichever comes first, the new popout or the new centre, places it.
    property bool sliding: false
    property string placed: ""
    Timer {
        id: slideEnd
        interval: Math.max(1, M.microMs(Config.motion))
        onTriggered: win.sliding = false
    }
    readonly property real liveCx: strip.popoutCx
    onLiveCxChanged: place()
    function place() {
        const p = strip.popout;
        if (!p)
            return;
        const key = p.key + "@" + p.width;
        if (shown && current && key !== placed) {
            sliding = true;
            slideEnd.restart();
        }
        placed = key;
        cx = strip.popoutCx;
    }

    // From one popout to another: the old content fades out while the card slides to the new
    // pill, then the new content fades in while the card takes its height; nothing shows at the
    // old size or doubled. The same popout at another width changes in place.
    property real contentO: 1
    property bool resizing: false
    SequentialAnimation {
        id: swap
        NumberAnimation {
            target: win
            property: "contentO"
            to: 0
            duration: Math.round(M.microMs(Config.motion) / 2)
        }
        ScriptAction {
            script: {
                win.resizing = true;
                win.current = win.strip.popout;
            }
        }
        NumberAnimation {
            target: win
            property: "contentO"
            to: 1
            duration: M.microMs(Config.motion)
        }
        ScriptAction {
            script: win.resizing = false
        }
    }

    readonly property var wanted: strip.popout
    onWantedChanged: {
        const g = ++generation;
        alive.kick();
        if (wanted) {
            place();
            if (shown && seen && current && current.key !== wanted.key) {
                swap.restart();
            } else if (!swap.running) {
                contentO = 1;
                resizing = false;
                current = wanted;
            }
            owner.stopGuard();
            owner.mapped = true;
            // A new popout starts with the focus on none of its rows: Tab reaches the first.
            keys.forceActiveFocus();
            // A frame later, so the window maps first and the card drops in; not if it closed
            // again in the same event round.
            Qt.callLater(() => {
                if (win.generation === g && win.strip.popout) {
                    win.seen = true;
                    owner.shown = true;
                }
            });
        } else {
            // Closed while swapping: the card leaves with what it holds.
            swap.stop();
            resizing = false;
            owner.shown = false;
            if (!mapped)
                return;
            // Never shown (closed before the card came): no animation will end to unmap it.
            if (!seen)
                Qt.callLater(() => {
                    if (win.generation === g && !win.strip.popout)
                        win.unmap();
                });
            else
                owner.leftPanel();
        }
    }
    function unmap() {
        if (strip.popout)
            return;
        owner.stopGuard();
        owner.mapped = false;
        seen = false;
        current = null;
        contentO = 1;
    }

    screen: strip.screen
    visible: mapped
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "drift-bar-popout"
    WlrLayershell.layer: WlrLayer.Top
    // An open popout takes the keyboard (Escape closes it, Tab and the arrow keys move through
    // what it holds) and gives it back when it closes.
    WlrLayershell.keyboardFocus: win.shown ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    mask: Region {
        y: BarLook.gap + BarLook.thickness
        width: win.width
        height: Math.max(0, win.height - BarLook.gap - BarLook.thickness)
    }

    // Leaving ends with present = false: only then is the window unmapped.
    Appear {
        id: ap
        shown: win.shown
        cfg: Config.motion
        onPresentChanged: if (!present)
            win.unmap()
    }

    // Repaints while the card comes, goes or slides to another pill, and a moment after new
    // content, a hover, a press or Tab in it; a popout left open leaves the monitor still.
    KeepAlive {
        id: alive
        running: ap.running || win.sliding || swap.running
        area: win.mapped ? card : null
    }
    // Content that changes its height by itself (a notification that grows into the open list, a
    // device row): the monitor keeps repainting while it moves.
    Connections {
        target: card
        function onImplicitHeightChanged() {
            if (win.mapped)
                alive.kick();
        }
    }

    // A click outside the card closes it. On its own monitor this area takes it; a click on another
    // monitor comes as binds.lua's `driftbar:click-<monitor>` (Bar.qml): on real outputs
    // Hyprland does not hand this window that press. The area still reaches past the window, where
    // a nested Hyprland does. Nothing is mapped on the other monitors, where it would stand
    // over a fullscreen app.
    ClickOutside {
        onClicked: win.strip.closePopout()
    }

    // Escape closes the popout from the moment it opens, wherever the focus is in it (the card is
    // inside the scope: a key nothing in the card takes comes here); Tab moves through its buttons
    // and rows, Up and Down do the same in a list.
    FocusScope {
        id: keys
        objectName: "popoutKeys"
        anchors.fill: parent
        focus: true
        Keys.onEscapePressed: win.strip.closePopout()
        Keys.onDownPressed: event => {
            (keys.Window.activeFocusItem ?? keys).nextItemInFocusChain(true)?.forceActiveFocus(Qt.TabFocusReason);
            event.accepted = true;
        }
        Keys.onUpPressed: event => {
            (keys.Window.activeFocusItem ?? keys).nextItemInFocusChain(false)?.forceActiveFocus(Qt.BacktabFocusReason);
            event.accepted = true;
        }

        PopoutCard {
            id: card
            spec: win.current
            shown: win.shown
            originX: win.cx - x
            height: implicitHeight
            contentOpacity: win.contentO
            // Cut while it takes the new popout's height: the new content is in before the card is.
            clip: win.resizing
            // The screen below the bar, a gap short of its lower edge: a taller popout scrolls.
            maxHeight: win.height - BarLook.popoutTop - BarLook.gap + 2 * bleed
            x: Math.round(Math.max(BarLook.outerGap - bleed, Math.min(win.width - width - BarLook.outerGap + bleed, win.cx - width / 2)))
            y: BarLook.popoutTop - bleed
            opacity: ap.o
            scale: bare ? 1 : ap.s
            transformOrigin: Item.Top
            transform: Translate {
                y: card.bare ? 0 : -ap.lift
            }

            Behavior on height {
                enabled: win.resizing
                NumberAnimation {
                    duration: M.moveMs(Config.motion)
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: M.sizeCurve(Config.motion)
                }
            }

            Behavior on x {
                enabled: win.sliding && win.shown && ap.p > 0.99
                NumberAnimation {
                    duration: M.moveMs(Config.motion)
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: M.microCurve(Config.motion)
                }
            }

            layer.enabled: DriftSettings.shadow || ap.blur > 0.001
            layer.effect: DriftShadow {
                driver: ap
            }
        }
    }
}
