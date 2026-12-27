import QtQuick
import "../../kit/qs"

// drift · Time in the Drift bar. A click opens the timer and alarm (Popout); when one rings, the bar on
// the focused monitor opens it by itself.
TimePill {
    id: root

    property var bar: null
    // In the centre zone the bar puts this pill's middle, the colon, on the screen centre (docs/WIDGETS.md).
    readonly property bool barCentre: true
    property bool popoutOpen: false
    readonly property real popoutWidth: Sizes.popoutNarrow
    readonly property Component popout: Component {
        Popout {
            timers: root.timers
        }
    }
    // The timer and alarm (one for every bar), for whoever holds this widget (the bar test).
    readonly property QtObject timers: Timers

    Connections {
        target: Timers
        function onRang() {
            if (root.bar && Timers.ringScreen !== "" && Timers.ringScreen === root.bar.screen?.name && !root.popoutOpen)
                root.bar.openPopout();
        }
    }
}
