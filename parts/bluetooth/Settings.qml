import QtQuick
import Quickshell.Io
import "../../kit"
import "../../kit/motion"
import "../../kit/qs"
import "../../kit/services"
import "defaults.js" as D

// Bluetooth through BlueZ (the kit's Bluetooth service): on or off, visible to other devices,
// the paired devices (connect, disconnect, forget; open one for its name, whether it is trusted
// to connect by itself, its battery and address), and a "Search" button for a new one; a click
// on a found device pairs it (the service's setSearching and pair, as Quick Settings does). A code
// or a yes the device needs comes up in the Drift bar's pairing prompt (PairPrompt.qml). Blueman,
// optional (deps.json), sends files: its "More" row shows only where blueman-manager is installed.
DriftPage {
    id: page
    store: "driftBluetooth"
    defaults: D.defaults

    // A property: children of the page are laid out as rows.
    readonly property ServiceRef bluetoothRef: ServiceRef {
        service: Bluetooth
    }
    readonly property var adapter: Bluetooth.adapter
    readonly property var paired: Bluetooth.pairedDevices
    readonly property var found: Bluetooth.foundDevices
    // The paired device whose options are open (its address).
    property string opened: ""
    // Whether this page made the computer visible (it hides it again when it closes).
    property bool madeVisible: false
    // Whether blueman-manager is on PATH (asked when the page opens): Blueman is optional.
    property bool hasBlueman: false

    readonly property Process bluemanCheck: Process {
        command: ["sh", "-c", "command -v blueman-manager"]
        running: true
        onExited: code => page.hasBlueman = code === 0
    }

    function search(on) {
        Bluetooth.setSearching(on);
        if (on)
            searchEnd.restart();
        else
            searchEnd.stop();
    }
    // A search ends by itself after two minutes (BlueZ would go on as long as it is asked).
    readonly property Timer searchEnd: Timer {
        interval: 120000
        onTriggered: page.search(false)
    }

    Component.onDestruction: {
        Bluetooth.setSearching(false);
        if (madeVisible)
            Bluetooth.setDiscoverable(false);
    }

    DriftCard {
        DriftToggleRow {
            width: parent?.width ?? 0
            text: "Use Bluetooth"
            description: !page.adapter ? "No Bluetooth adapter" : Bluetooth.adapterState === "blocked" ? "Blocked by a switch or airplane mode" : page.adapter.name
            checked: Bluetooth.enabled
            enabled: !!page.adapter && Bluetooth.adapterState !== "blocked"
            onEdited: on => Bluetooth.setEnabled(on)
        }
        DriftToggleRow {
            objectName: "btVisible"
            visible: Bluetooth.enabled
            width: parent?.width ?? 0
            text: "Visible to other devices"
            description: Bluetooth.discoverable ? "As " + (page.adapter?.name ?? "") : ""
            checked: Bluetooth.discoverable
            onEdited: on => {
                page.madeVisible = on;
                Bluetooth.setDiscoverable(on);
            }
        }
    }

    DriftCard {
        title: "Devices"
        visible: Bluetooth.enabled && page.paired.length > 0

        // Keyed by address: a device that comes or goes leaves the others' open fold.
        KeyedModel {
            id: pairedRows
            source: page.paired
            key: d => String(d.address)
            keepLeaving: false
        }
        Repeater {
            model: pairedRows

            delegate: DriftRow {
                id: row
                required property string key
                readonly property var dev: pairedRows.values[key] ?? ({})
                readonly property bool open: page.opened === String(dev.address)

                objectName: "btDevice:" + dev.address
                width: parent?.width ?? 0
                iconName: Bluetooth.iconName(dev)
                iconColor: dev.connected ? Ui.primary : Ui.surfaceVariantText
                text: dev.name
                description: Bluetooth.statusText(dev) + (dev.trusted ? " · auto-connect" : "")
                clickable: !dev.connected
                onClicked: dev.connect()

                DriftIconButton {
                    visible: row.dev.connected
                    iconName: "link_off"
                    text: "Disconnect"
                    anchors.verticalCenter: parent.verticalCenter
                    onClicked: row.dev.disconnect()
                }
                DriftIconButton {
                    objectName: "btOptions"
                    iconName: row.open ? "expand_less" : "tune"
                    text: row.open ? "Close" : "Options"
                    anchors.verticalCenter: parent.verticalCenter
                    onClicked: page.opened = row.open ? "" : String(row.dev.address)
                }
                DriftRemoveButton {
                    what: "Forget"
                    anchors.verticalCenter: parent.verticalCenter
                    onConfirmed: row.dev.forget()
                }

                below: Fold {
                    open: row.open
                    cfg: Ui.motion
                    width: parent?.width ?? 0
                    spacing: Ui.spaceS

                    DriftField {
                        objectName: "btName"
                        width: parent.width
                        label: "Name"
                        placeholderText: row.dev.deviceName
                        text: row.dev.name
                        onEditingFinished: {
                            if (text.trim() !== row.dev.name)
                                Bluetooth.rename(row.dev, text);
                        }
                    }
                    DriftToggleRow {
                        objectName: "btTrusted"
                        width: parent.width
                        paintBackground: false
                        paddingH: 0
                        text: "Connect automatically when in range"
                        description: row.dev.trusted ? "On: trusted, reconnects when it comes in range" : "Off: connect it here by hand"
                        checked: row.dev.trusted
                        onEdited: on => Bluetooth.setTrusted(row.dev, on)
                    }
                    DriftRow {
                        objectName: "btBattery"
                        visible: Bluetooth.batteryText(row.dev) !== ""
                        width: parent.width
                        paintBackground: false
                        paddingH: 0
                        text: "Battery"

                        DriftLabel {
                            anchors.verticalCenter: parent.verticalCenter
                            text: Bluetooth.batteryText(row.dev)
                            color: Ui.surfaceVariantText
                            font.family: Ui.monoFamily
                        }
                    }
                    DriftRow {
                        width: parent.width
                        paintBackground: false
                        paddingH: 0
                        text: "Address"

                        DriftLabel {
                            anchors.verticalCenter: parent.verticalCenter
                            text: row.dev.address
                            color: Ui.surfaceVariantText
                            font.family: Ui.monoFamily
                        }
                    }
                }
            }
        }
    }

    DriftCard {
        title: "Pair a new device"
        visible: Bluetooth.enabled

        DriftRow {
            objectName: "btSearch"
            width: parent?.width ?? 0
            iconName: Bluetooth.searching ? "bluetooth_searching" : "search"
            iconColor: Ui.surfaceVariantText
            text: Bluetooth.searching ? "Searching…" : "New devices"
            description: Bluetooth.searching && page.found.length > 0 ? page.found.length + " found" : ""

            PillButton {
                anchors.verticalCenter: parent.verticalCenter
                text: Bluetooth.searching ? "Stop" : "Search"
                iconName: Bluetooth.searching ? "stop" : "search"
                on: !Bluetooth.searching
                onClicked: page.search(!Bluetooth.searching)
            }
        }

        Repeater {
            model: Bluetooth.searching ? page.found : []

            delegate: DriftRow {
                required property var modelData
                readonly property var dev: modelData

                objectName: "btFound:" + dev.address
                width: parent?.width ?? 0
                iconName: Bluetooth.iconName(dev)
                iconColor: Ui.surfaceVariantText
                text: dev.name
                description: dev.pairing ? "Pairing…" : dev.address
                clickable: !dev.pairing
                onClicked: Bluetooth.pair(dev)
            }
        }
    }

    DriftCard {
        objectName: "btMore"
        visible: page.hasBlueman
        title: "More"
        DriftAction {
            iconName: "bluetooth_searching"
            text: "Send files"
            description: "In Blueman"
            command: ["blueman-manager"]
        }
    }
}
