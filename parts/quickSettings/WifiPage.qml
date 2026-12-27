import QtQuick
import "../../kit/qs"
import "../../kit/services" as K
import "../../kit/services/network.js" as N
import "../../kit/bar"
import "../wifi" as Wifi

// Quick Settings' Wi-Fi page: on or off, the networks around (scanned while it shows), a
// click joins one; a new WPA personal one asks for its password in its row, an enterprise one
// for a user name and password (method and server check under "More"). Behind a captive portal
// (hotel, train) a row on top opens its sign-in page; while a cable is the connection in use, a
// row on top names it. Forgetting networks, joining one that doesn't show its name, VPN setup
// and the rest: drift · Network.
Column {
    id: wifi

    signal back
    signal settingsRequested
    // A command to run once Quick Settings is closed (the portal's page).
    signal run(var cmd)

    // The network whose row asks for a password, and what it asks ("psk" or "eap").
    property var asking: null
    // The list keeps its order while a row asks, so the form keeps what was typed.
    readonly property bool holding: asking !== null
    onHoldingChanged: K.Network.orderHolds += holding ? 1 : -1
    Component.onDestruction: if (holding) K.Network.orderHolds -= 1
    property string askKind: ""

    spacing: Sizes.spaceXS

    // Scans, and reads the cable's connection, while the page shows.
    K.ServiceRef {
        service: K.Network
        modules: ["scan", "details"]
        active: wifi.visible
    }
    readonly property var cable: K.Network.wired.find(w => w.state === 100) ?? null

    PageHead {
        title: "Wi-Fi"
        action: K.Network.wifiEnabled ? "Turn off" : "Turn on"
        onBack: wifi.back()
        onActed: K.Network.setWifiEnabled(!K.Network.wifiEnabled)
    }

    PageRow {
        objectName: "cable"
        visible: K.Network.ethernetConnected
        text: "Cable"
        description: [wifi.cable?.connection ?? "", N.linkSpeed(wifi.cable?.speed ?? 0)].filter(x => x !== "").join(" · ") || "Connected"
        current: true
        clickable: false
        leading: Component {
            MaterialIcon {
                name: "settings_ethernet"
                size: Sizes.iconL
                color: Colours.text
            }
        }
    }

    PageRow {
        visible: K.Network.portal
        text: "Sign in to " + K.Network.portalName
        description: "Opens the network's sign-in page"
        leading: Component {
            MaterialIcon {
                name: "login"
                size: Sizes.iconL
                color: Colours.text
            }
        }
        onClicked: wifi.run(K.Network.portalCommand)
    }

    EmptyState {
        objectName: "wifiEmpty"
        visible: !K.Network.wifiEnabled || K.Network.sortedNetworks.length === 0
        width: parent.width
        iconName: K.Network.wifiEnabled ? "wifi_find" : "wifi_off"
        text: K.Network.wifiEnabled ? "No networks found" : K.Network.wifiHardwareEnabled ? "Wi-Fi is off" : "Turned off by a switch on the machine"
    }

    Column {
        id: list
        width: parent.width
        visible: K.Network.wifiEnabled
        spacing: Sizes.spaceXXS

        // A network that comes in reach grows in, one that goes shrinks away.
        KeyedColumn {
            width: parent.width
            source: K.Network.sortedNetworks
            key: n => n.name
            gap: Sizes.spaceXXS

            delegate: Column {
                id: entry
                required property var modelData
                readonly property var net: modelData
                readonly property bool asked: wifi.asking === net
                width: list.width

                PageRow {
                    id: netRow
                    text: entry.net.name
                    description: K.Network.networkStatus(entry.net)
                    current: entry.net.connected
                    button: entry.net.connected ? "Disconnect" : ""
                    clickable: !entry.net.connected && !entry.net.stateChanging
                    leading: Component {
                        Glyph {
                            kind: "wifi"
                            level: N.wifiBars(N.percent(entry.net.signalStrength))
                            litColor: Colours.text
                        }
                    }
                    onClicked: {
                        const k = K.Network.join(entry.net);
                        wifi.asking = k ? entry.net : null;
                        wifi.askKind = k;
                    }
                    onButtonClicked: entry.net.disconnect()
                }

                // What joining asks, in the row of the network it is for; it slides open.
                // The same form as drift · Network's.
                Wifi.JoinForm {
                    popout: true
                    kind: wifi.askKind
                    subject: entry.net.name
                    open: entry.asked
                    cfg: DriftSettings.motion
                    x: netRow.textX
                    width: list.width - x
                    fieldWidth: width - Sizes.spaceS
                    bottomPadding: Sizes.spaceSM
                    onSubmitted: values => {
                        if (K.Network.submitJoin(entry.net, wifi.askKind, values))
                            wifi.asking = null;
                    }
                    onCanceled: wifi.asking = null
                }
            }
        }
    }

    MenuRow {
        text: "Network settings"
        more: true
        onClicked: wifi.settingsRequested()
    }
}
