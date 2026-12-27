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

// drift · Switcher's windows: its state (SwitcherState.qml, which tests load alone) and
// one window per monitor; what a window shows is Card.qml.
SwitcherState {
    id: root

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: win
            required property var modelData

            readonly property int gap: Sizes.spaceL
            readonly property int pad: Sizes.panelPad
            // Room the selection ring and zoom stand out of a cell, kept inside the scrolled view.
            readonly property int inset: Sizes.spaceM
            readonly property int titleH: Config.conf.titles ? Sizes.controlS : 0
            // The previews shrink until the rows fit the monitor, to 60 px at the least;
            // below that the grid scrolls and keeps the pick in view.
            readonly property var fit: Fit.layout(root.windows.length, Config.previewHeight, titleH, gap, width * 0.86 - (pad + inset) * 2, height * 0.86 - (pad + inset) * 2, 60)
            readonly property real previewH: fit.ph
            readonly property real cardW: fit.cardW
            readonly property int cols: fit.cols

            screen: modelData
            visible: (root.mapped || root.grab) && modelData.name === root.screenName
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.namespace: "drift-switcher"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: (root.shown || root.grab) ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }

            onVisibleChanged: if (visible)
                card.focusKeys()

            // Leaving ends with present = false: only then is the window unmapped.
            Appear {
                id: ap
                shown: root.shown
                cfg: root.cfg
                onPresentChanged: if (!present)
                    root.finish()
            }

            // Keeps the monitor repainting while something moves (motion/KeepAlive.qml): the panel
            // coming or going, a new pick, new content, the pointer. With "Live window previews" on it runs
            // as long as the switcher is up: a still monitor gets no frame callbacks, so a preview's new
            // frames would wait for the next input as an animation does.
            KeepAlive {
                id: alive
                running: Config.conf.livePreviews ? root.mapped : ap.running
                area: win.contentItem
            }
            Connections {
                target: root
                function onSelChanged() {
                    alive.kick();
                }
                function onOpening() {
                    alive.kick();
                }
            }

            Scrim {
                driver: ap
                dim: Config.dim
            }

            // A click on another monitor closes it, as Escape does (ClickOutside).
            ClickOutside {
                onClicked: root.close("a click outside")
            }

            Card {
                id: card
                switcher: root
                panelWindow: win
                appearance: ap
            }
        }
    }
}
