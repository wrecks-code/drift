import QtQuick
import "../../kit"
import "../../kit/motion"
import "../../kit/qs"
import "../../kit/services"
import "../../kit/services/network.js" as N
import "defaults.js" as D

// drift · Network: Wi-Fi, cable and VPN through NetworkManager (the kit's Network service): on or off, the connected network's
// details (signal, band, addresses, DNS) and its password as a QR code (ShareCode.qml), the
// networks around with a "Scan" button (joining one: a WPA personal network's row asks for its
// password, an enterprise one's for a user name and password, method and server check under
// "More"; JoinForm.qml), "Join another network" for one that doesn't show its name, the saved
// networks (in reach or not: forget, join by itself or not), a cable (on or off, its details), VPNs.
// When NetworkManager itself needs a password (a saved one forgotten or wrong, nmcli, WPA-Enterprise)
// the Drift bar asks in its own prompt (SecretPrompt.qml); this page holds its look.
// Everything else (priorities, setting up a VPN) is Network Connections' job.
DriftPage {
    id: page
    store: "driftWifi"
    defaults: D.defaults

    // A property: children of the page are laid out as rows.
    readonly property ServiceRef networkRef: ServiceRef {
        service: Network
    }
    // Scan and read the connected network's details while the page shows.
    readonly property ServiceRef watchRef: ServiceRef {
        service: Network
        modules: ["scan", "details"]
        active: page.visible
    }
    // The network whose row asks for a password, and what it asks ("psk" or "eap").
    property var asking: null
    // The list keeps its order while a row asks, so the form keeps what was typed.
    readonly property bool holding: asking !== null
    onHoldingChanged: Network.orderHolds += holding ? 1 : -1
    property string askKind: ""
    // Whether the "Join another network" row is open; it closes once that network is joined.
    property bool hiddenOpen: false
    // Whether it was sent since it opened (only then its line shows how it went).
    property bool hiddenSent: false
    onHiddenOpenChanged: hiddenSent = false
    readonly property Connections joined: Connections {
        target: Network
        function onAddBusyChanged() {
            if (!Network.addBusy && Network.addHidden && Network.addExit === 0)
                page.hiddenOpen = false;
        }
    }

    function join(n) {
        const k = Network.join(n);
        asking = k ? n : null;
        askKind = k;
    }

    // Whether the connected network's QR code is open (its password is read only then).
    property bool sharing: false
    onSharingChanged: sharing ? Network.readShare() : Network.forgetShare()
    readonly property Connections leftNetwork: Connections {
        target: Network
        function onSsidChanged() {
            page.sharing = false;
        }
    }

    Component.onDestruction: {
        Network.forgetShare();
        if (holding)
            Network.orderHolds -= 1;
    }

    DriftCard {
        title: "Wi-Fi"

        DriftToggleRow {
            width: parent?.width ?? 0
            text: "Use Wi-Fi"
            description: !Network.available ? "NetworkManager isn't running" : !Network.wifiDevice ? "No Wi-Fi adapter" : !Network.wifiHardwareEnabled ? "Turned off by a switch on the machine" : Network.wifiConnected ? "Connected to " + Network.ssid : ""
            checked: Network.wifiEnabled
            enabled: Network.available && Network.wifiHardwareEnabled
            onEdited: on => Network.setWifiEnabled(on)
        }
    }

    DriftCard {
        title: "Networks"
        visible: Network.wifiEnabled && !!Network.wifiDevice

        DriftRow {
            objectName: "wifiScan"
            width: parent?.width ?? 0
            iconName: Network.scanning ? "wifi_find" : "travel_explore"
            iconColor: Ui.surfaceVariantText
            text: Network.scanning ? "Searching…" : Network.sortedNetworks.length === 1 ? "1 network" : Network.sortedNetworks.length + " networks"

            PillButton {
                anchors.verticalCenter: parent.verticalCenter
                text: "Scan"
                iconName: "refresh"
                enabled: !Network.scanning
                onClicked: Network.scan()
            }
        }
        DriftNote {
            kind: "error"
            visible: Network.scanFailed && !Network.scanning
            text: "The last scan didn't work"
        }

        Repeater {
            model: Network.sortedNetworks

            delegate: DriftRow {
                id: row
                required property var modelData
                readonly property var net: modelData
                readonly property int strength: N.percent(net.signalStrength)
                readonly property bool asked: page.asking === net

                width: parent?.width ?? 0
                iconName: ["wifi_1_bar", "wifi_1_bar", "wifi_2_bar", "wifi"][N.wifiBars(strength)]
                iconColor: net.connected ? Ui.primary : Ui.surfaceVariantText
                text: net.name
                description: Network.networkStatus(net)
                clickable: !net.connected && !net.stateChanging
                onClicked: page.join(net)

                DriftIcon {
                    visible: row.net.connected
                    name: "check"
                    size: Ui.iconL
                    color: Ui.primary
                    anchors.verticalCenter: parent.verticalCenter
                }
                DriftIconButton {
                    visible: row.net.connected
                    iconName: "link_off"
                    text: "Disconnect"
                    anchors.verticalCenter: parent.verticalCenter
                    onClicked: row.net.disconnect()
                }
                DriftRemoveButton {
                    visible: row.net.known
                    what: "Forget"
                    anchors.verticalCenter: parent.verticalCenter
                    onConfirmed: row.net.forget()
                }

                below: JoinForm {
                    kind: page.askKind
                    open: row.asked
                    subject: row.net.name
                    onSubmitted: values => {
                        if (Network.submitJoin(row.net, page.askKind, values))
                            page.asking = null;
                    }
                    onCanceled: page.asking = null
                }
            }
        }

        DriftRow {
            width: parent?.width ?? 0
            iconName: "add"
            iconColor: Ui.surfaceVariantText
            text: "Join another network"
            description: "Hidden network"
            clickable: !page.hiddenOpen
            onClicked: page.hiddenOpen = true

            below: JoinForm {
                named: true
                open: page.hiddenOpen
                subject: "the network"
                status: page.hiddenSent ? Network.hiddenStatus : ""
                onSubmitted: values => page.hiddenSent = Network.joinHidden(values) || page.hiddenSent
                onCanceled: page.hiddenOpen = false
            }
        }
    }

    DriftCard {
        title: "Connection"
        visible: Network.wifiEnabled && Network.wifiConnected

        Repeater {
            model: Network.wifiDetails

            delegate: DetailRow {
                within: page
                objectName: "wifiDetail:" + modelData.label
            }
        }

        DriftRow {
            id: shareRow
            objectName: "wifiShare"
            width: parent?.width ?? 0
            iconName: "qr_code_2"
            iconColor: Ui.surfaceVariantText
            text: "Share this network"
            description: page.sharing && Network.shareBusy ? "Reading the password…" : ""

            PillButton {
                anchors.verticalCenter: parent.verticalCenter
                text: page.sharing ? "Hide" : "Show code"
                onClicked: page.sharing = !page.sharing
            }

            below: Fold {
                id: shareFold
                open: page.sharing && Network.shareText !== ""
                cfg: Ui.motion
                width: parent?.width ?? 0

                ShareCode {
                    width: parent.width
                    text: shareFold.open ? Network.shareText : ""
                    password: shareFold.open ? Network.sharePassword : ""
                }
            }
        }
        DriftNote {
            kind: "error"
            visible: page.sharing && !Network.shareBusy && Network.shareError !== ""
            text: Network.shareError
        }
    }

    DriftCard {
        title: "Saved networks"
        visible: Network.savedNetworks.length > 0

        Repeater {
            model: Network.savedNetworks

            delegate: DriftRow {
                required property var modelData
                width: parent?.width ?? 0
                toggle: joinSwitch
                iconName: modelData.connected ? "wifi" : "bookmark"
                iconColor: modelData.connected ? Ui.primary : Ui.surfaceVariantText
                text: modelData.name
                description: Network.savedLine(modelData)

                DriftRemoveButton {
                    what: "Forget"
                    anchors.verticalCenter: parent.verticalCenter
                    onConfirmed: Network.forgetSaved(modelData.uuid)
                }
                DriftSwitch {
                    id: joinSwitch
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Join " + modelData.name + " by itself"
                    checked: modelData.autoJoin
                    onToggled: on => Network.setAutoJoin(modelData.uuid, on)
                }
            }
        }
    }

    // A cable (a dock's adapter too): on or off per device, and the connected one's details.
    DriftCard {
        title: "Wired"
        visible: Network.wiredDevices.length > 0

        Repeater {
            model: Network.wired

            delegate: DriftToggleRow {
                required property var modelData
                width: parent?.width ?? 0
                objectName: "wired:" + modelData.device
                text: Network.wired.length > 1 ? modelData.device : "Cable"
                description: N.wiredLine(modelData)
                checked: N.wiredOn(modelData)
                enabled: modelData.state >= 30
                onEdited: on => Network.setWired(modelData.device, on)
            }
        }

        Repeater {
            model: Network.wiredDetails

            delegate: DetailRow {
                within: page
                objectName: "wiredDetail:" + modelData.label
            }
        }
    }

    DriftCard {
        title: "VPN"
        visible: Network.vpnProfiles.length > 0

        Repeater {
            model: Network.vpnProfiles

            delegate: DriftToggleRow {
                required property var modelData
                width: parent?.width ?? 0
                text: modelData.name
                description: Network.vpnLine(modelData)
                checked: Network.vpnActive.some(c => c.uuid === modelData.uuid)
                enabled: !Network.vpnBusy
                onEdited: on => on ? Network.connectVpn(modelData.uuid) : Network.disconnectVpn(modelData.uuid)
            }
        }
    }

    DriftCard {
        title: "More"
        DriftAction {
            iconName: "settings_ethernet"
            text: "Network Connections"
            description: "Priorities, fixed addresses and VPNs (nm-connection-editor)"
            command: ["nm-connection-editor"]
        }
    }

    DriftCard {
        title: "Related"
        DriftLink { to: "driftNetworkTraffic" }
    }
}
