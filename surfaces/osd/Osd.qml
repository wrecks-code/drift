import QtQuick
import Quickshell
import Quickshell.Wayland
import "kit/motion"
import "kit/qs"

// drift · OSD: the popup for volume, mic, output, player volume, brightness, lock keys and keep
// awake. One window per monitor; the state is OsdState.qml, what a window shows Card.qml.
Scope {
    id: root

    readonly property alias mapped: st.mapped
    readonly property alias shown: st.shown
    // Appear has a property `st` of its own (its motion style): inside it, this name reaches the state.
    readonly property OsdState surface: st
    readonly property alias data: st.data
    readonly property alias targets: st.targets
    readonly property alias events: st.events

    function show(d) {
        st.show(d);
    }
    function close(how) {
        st.close(how);
    }
    function preview(screen) {
        st.preview(screen);
    }
    function reveal(monitors, focused) {
        st.reveal(monitors, focused);
    }

    OsdState {
        id: st
    }

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: win
            required property var modelData
            readonly property bool low: Config.conf.position === "bottom"

            screen: modelData
            visible: root.mapped && root.targets.includes(modelData.name)
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.namespace: "drift-osd"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            mask: Region {}
            anchors.bottom: low
            // The card ends 16 px above the edge, or above the dock where it shows; the rest is room
            // for the shadow. `raise` lifts it by that much of the screen's height on top.
            margins.bottom: low ? root.surface.dockRoom.room(modelData.name) - 16 + Math.round(modelData.height * Config.conf.raise / 100) : 0
            // size-exempt: room around the OSD card for its shadow
            implicitWidth: card.width + 64
            // size-exempt: room around the OSD card for its shadow
            implicitHeight: card.height + 64

            // Leaving ends with present = false: only then is the window unmapped.
            Appear {
                id: ap
                shown: root.shown
                cfg: Config.motion
                onPresentChanged: if (!present)
                    root.surface.finish()
            }

            // Repaints while the card comes or goes and for a moment after each new value (its bar
            // moves to it), not the whole time it stays (motion/KeepAlive.qml).
            // The card's water moves to a new level too (Card.moving); its wave keeps its own frames.
            KeepAlive {
                id: alive
                running: ap.running || card.moving
            }
            Connections {
                target: st
                function onDataChanged() {
                    alive.kick();
                }
                function onRefreshed(arriving) {
                    card.restart(arriving);
                }
            }

            Card {
                id: card
                anchors.centerIn: parent
                info: root.data
                size: Config.conf.size
                motion: Config.motion
                opacity: ap.o
                scale: ap.s
                transform: Translate {
                    y: ap.lift
                }

                layer.enabled: DriftSettings.shadow || ap.blur > 0.001
                layer.effect: DriftShadow {
                    driver: ap
                }
            }
        }
    }
}
