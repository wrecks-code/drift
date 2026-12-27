import QtQuick
import Quickshell
import Quickshell.Wayland
import "../kit/motion"
import "../kit/motion/motion.js" as M
import "../kit/qs/bar-geometry.js" as Geo
import "../kit/qs"
import qs

// One monitor's bar window: a layer across the top that reserves the strip plus its gap (56 px at Normal size), takes clicks on all of it, and asks the compositor to blur what is
// behind the strip. Burn-in protection (BarGuard): with auto-hide the bar reserves nothing
// while it is away and takes the pointer only on the top edge; when it slides in it reserves its
// strip again ("Make room", the default: the windows shrink once, as it shows, and grow back once,
// as it hides) or slides over the windows ("Over windows": they keep their size). Either way it
// has its own background opacity, 100% by default, so nothing shows through it; the normal
// opacity counts on monitors without auto-hide. Pixel shift and dimming move and fade the strip,
// not the window.
// Hide the bar: "Always" as above; "Smart" the same while a window reaches into the strip
// (`covered`, from Bar.qml's CoveredMonitors), shown and reserving like "Never" while none does.
// window-exempt: the bar, one per monitor (Variants in Bar.qml), mapped for as long as its monitor is there; it never opens or closes
PanelWindow {
    id: win

    readonly property alias strip: strip
    readonly property alias guard: guard
    // Hyprland's monitors and the focused one's name (Bar.qml), for each protection's monitors.
    property var monitors: null
    property string focused: ""
    // Smart: a window on this monitor's shown workspace reaches into the strip.
    property bool covered: false
    readonly property string screenName: screen?.name ?? ""
    // Auto-hide in Drift's motion, as the dock hides: the strip slides by the Appear's
    // travel and fades with its opacity, its shadow with it. "Reduce motion": no slide, a fade.
    Appear {
        id: shownMotion
        shown: guard.shown
        cfg: Config.motion
    }
    // The strip's slide: 0 shown, minus the window's height away.
    readonly property real slide: -height * shownMotion.travel
    // Whether any of the strip shows (sliding in or out, or there).
    readonly property bool showing: shownMotion.present
    // The pointer's way in while the bar is away: the top rows of the screen.
    readonly property int edgeRows: 2

    BarGuard {
        id: guard
        makeRoom: Config.autoHideMode !== "over"
        hideMode: Geo.barOn(Config.conf.autoHideMonitors, win.monitors, win.focused, win.screenName) ? Config.hideMode : "never"
        covered: win.covered
        revealMs: Config.showAfterMs
        hideMs: Config.hideAfterMs
        pixelShift: Config.pixelShift && Geo.barOn(Config.conf.pixelShiftMonitors, win.monitors, win.focused, win.screenName)
        dim: Config.dimIdle && Geo.barOn(Config.conf.dimIdleMonitors, win.monitors, win.focused, win.screenName)
        shiftPixels: Config.shiftPixels
        shiftMs: Config.shiftMinutes * 60000
        dimOpacity: Config.dimOpacity
        hovered: hover.hovered
        popoutOpen: strip.popout !== null
        idle: idleMonitor.isIdle
    }
    IdleMonitor {
        id: idleMonitor
        enabled: guard.dim
        timeout: Config.dimMinutes * 60
        respectInhibitors: false
    }

    // Unmapped while a fullscreen window shows on this monitor: one that maps during a game,
    // after a reload or an update, would stand over it. Under fullscreen it is not seen anyway.
    visible: !FullscreenMonitors.on(screenName)

    color: "transparent"
    anchors {
        top: true
        left: true
        right: true
    }
    implicitHeight: BarLook.gap + BarLook.thickness
    exclusiveZone: guard.reserves ? BarLook.gap + BarLook.thickness - 1 : 0
    WlrLayershell.namespace: "drift-bar"
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    // No input mask while shown: the window is the strip plus its gap and nothing else, so a click
    // anywhere in it (down to the screen edge) reaches the strip; the slots' hit areas span
    // its height. Away (auto-hide): only the top edge, and clicks below reach the windows.
    mask: guard.shown ? null : edge
    property Region edge: Region {
        x: 0
        y: 0
        width: win.width
        height: win.edgeRows
    }

    // Bound by hand, not with `item`: Region rebuilds on the item's own x/y/size only, never on the
    // strip's Translate, so the slide-in (and pixel shift) left the blur where the strip was away.
    property Region blurArea: Region {
        x: strip.background.x + guard.offset.x
        y: strip.background.y + guard.offset.y + win.slide
        width: strip.background.width
        height: strip.background.height
        radius: BarLook.radius
    }
    BackgroundEffect.blurRegion: Config.conf.blur && strip.backgroundOpacity > 0 && win.showing ? blurArea : null

    // The moment after the bar maps again (BarStrip.calm): the configure, the first refit and the
    // new focus all land in it.
    onVisibleChanged: if (visible)
        calmAfterMap.restart()
    Timer {
        id: calmAfterMap
        interval: 1000
    }

    KeepAlive {
        running: strip.moving || shownMotion.running
    }

    BarStrip {
        id: strip
        anchors.fill: parent
        screen: win.screen
        calm: !win.visible || calmAfterMap.running
        backgroundOpacity: guard.hiding ? Config.autoHideOpacity : Config.opacity
        opacity: guard.opacity * shownMotion.o
        transform: Translate {
            x: guard.offset.x
            y: guard.offset.y + win.slide
        }
        // Dimming is a fade, and stays one with "Reduce motion"; the auto-hide fade is the Appear's.
        Behavior on opacity {
            enabled: !shownMotion.running
            NumberAnimation {
                duration: M.microMs(Config.motion)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: M.microCurve(Config.motion)
            }
        }
    }
    // Not moved with the strip: it sees the pointer on the edge while the bar is away. On the
    // window's own item, an ancestor of the strip: an item over the strip with it would end Qt's
    // hover delivery there, and nothing in the strip would be hovered.
    HoverHandler {
        id: hover
    }
}
