import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import "../../kit/qs"
import "../../kit/services"
import "defaults.js" as D
import "../../kit/qs/settings.js" as DS

// drift · Wi-Fi's password prompt, run by the Drift bar: holds the Network service's "secrets"
// module (drift-nm-agent, NetworkManager's secret agent) and shows what NetworkManager asks for in
// an Overlay on the focused monitor: a forgotten or changed password, a wrong one (asked again),
// WPA-Enterprise sign-in, a VPN's password or one-time code (a VPN whose plugin has its own
// sign-in window, OpenConnect's, shows that window instead; the agent runs it). It also sends the
// captive portal notice (PortalNotice.qml).
Scope {
    id: scope

    readonly property alias asker: wifiAsk
    readonly property var conf: DS.read(DriftSettings.store("driftWifi"), D.defaults)

    readonly property ServiceRef networkRef: ServiceRef {
        service: Network
        modules: ["secrets"]
    }

    PortalNotice {}

    HyprMonitors {
        id: monitors
        events: true
    }

    SecretAsk {
        id: wifiAsk
        service: Network
        // The focused monitor by the one rule (kit/qs/hypr.js focused), else the owner's fallback.
        monitorName: () => monitors.focused || wifiAsk.fallbackScreen()
    }

    Variants {
        model: Quickshell.screens

        Overlay {
            id: win
            owner: wifiAsk
            WlrLayershell.namespace: "drift-bar-wifi"
            motion: DriftSettings.motion
            dim: DriftSettings.dim
            boxWidth: card.implicitWidth
            boxHeight: card.implicitHeight
            // The card's shake after a wrong answer.
            moving: card.moving

            SecretCard {
                id: card
                asker: wifiAsk
                anchors.fill: parent
                focusOnShow: win.active
            }
        }
    }
}
