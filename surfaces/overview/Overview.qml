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

// drift · Overview's windows: its state (OverviewState.qml, which tests load alone) and
// one window per monitor; what a window shows is Card.qml.
OverviewState {
    id: root

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: win
            required property var modelData
            readonly property bool main: modelData.name === root.screenName
            readonly property var mon: root.monitors[modelData.name] ?? null
            readonly property string wallpaper: root.wallpaperOn(modelData.name)
            readonly property real monX: mon?.x ?? 0
            readonly property real monY: mon?.y ?? 0
            readonly property real monW: mon ? mon.width / mon.scale : width
            readonly property real monH: mon ? mon.height / mon.scale : height
            readonly property var list: root.mapped ? root.workspacesOn(modelData.name) : []
            readonly property int active: root.activeOn(modelData.name)

            // A column top to bottom, like the vertical workspace slide (lower workspace above);
            // more than Config.perColumn workspaces start another column to the right.
            readonly property int n: Math.max(1, list.length)
            readonly property int cols: Math.ceil(n / Math.max(1, Config.perColumn))
            readonly property int rows: Math.ceil(n / cols)
            readonly property real gap: Config.gap
            readonly property real labelW: Config.conf.numbers ? Sizes.controlS + Sizes.spaceXL : 0
            readonly property real aspect: monW / Math.max(1, monH)
            readonly property real cardW: Math.min((height * 0.86 - gap * (rows - 1)) / rows * aspect, height * Config.cardSize * aspect, (width * 0.8 - (gap + labelW) * (cols - 1)) / cols)
            readonly property real cardH: cardW / aspect
            readonly property real k: cardW / Math.max(1, monW)

            screen: modelData
            visible: root.mapped && (main || Config.onAll)
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.namespace: "drift-overview"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: main ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }

            Appear {
                id: ap
                shown: root.shown
                cfg: root.cfg
                onPresentChanged: if (!present && win.main)
                    root.finish()
            }

            Scrim {
                driver: ap
                dim: root.dim
            }

            // On the pointer's monitor only, a click past the window closes the overview
            // (ClickOutside); with "All monitors" every monitor has its own window.
            ClickOutside {
                reach: !Config.onAll
                onClicked: root.close("a click outside")
            }

            // Repaints only while something moves, as the switcher's: coming and going, a pick,
            // new windows, the pointer; all the time it is up with "Live window previews" on (a still
            // monitor gets no frame callbacks, so the previews would stall as an animation does).
            KeepAlive {
                id: alive
                running: Config.conf.livePreviews ? root.mapped : ap.running
                area: win.contentItem
            }
            Connections {
                target: root
                function onOpening() {
                    alive.kick();
                }
                function onSelChanged() {
                    alive.kick();
                }
                function onClientsChanged() {
                    alive.kick();
                }
            }

            HoverHandler {
                onPointChanged: if (!root.pointerLive && root.moves.moved(point.scenePosition))
                    root.pointerLive = true
            }

            Card {
                overview: root
                panelWindow: win
                appearance: ap
            }
        }
    }
}
