import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import "../../kit/qs"
import "../../kit/services"

// drift · Bluetooth's pairing prompt, run by the Drift bar: holds the Bluetooth service's
// "pairing" module (drift-bt-agent, BlueZ's pairing agent) and shows what pairing needs in an
// Overlay on the focused monitor: a code to type on a keyboard, a code to compare with a phone,
// a PIN, a yes for a device that pairs from its side. In the bar, not on a page: a request comes
// whether or not Quick Settings or Settings is open (a phone pairs from its side, Settings
// runs in its own process), and the bar is always there.
Scope {
    id: scope

    readonly property alias asker: btAsk

    readonly property ServiceRef bluetoothRef: ServiceRef {
        service: Bluetooth
        modules: ["pairing"]
    }

    HyprMonitors {
        id: monitors
        events: true
    }

    PairAsk {
        id: btAsk
        service: Bluetooth
        // The focused monitor by the one rule (kit/qs/hypr.js focused), else the owner's fallback.
        monitorName: () => monitors.focused || btAsk.fallbackScreen()
    }

    Variants {
        model: Quickshell.screens

        Overlay {
            id: win
            owner: btAsk
            WlrLayershell.namespace: "drift-bar-bluetooth"
            motion: DriftSettings.motion
            dim: DriftSettings.dim
            boxWidth: card.implicitWidth
            boxHeight: card.implicitHeight
            // The card's shake after a wrong answer.
            moving: card.moving

            PairCard {
                id: card
                asker: btAsk
                anchors.fill: parent
                focusOnShow: win.active
            }
        }
    }
}
