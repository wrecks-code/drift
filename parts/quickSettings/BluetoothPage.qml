import QtQuick
import "../../kit/qs"
import "../../kit/services" as K

// Quick Settings' Bluetooth page: on or off, the paired devices (a click connects one,
// Disconnect on the one in use), and "Pair new device": a search while that list shows, a click
// pairs a found device and connects it. A code or a yes the device needs comes up in the bar's
// pairing prompt. Forgetting a device: drift · Bluetooth.
Column {
    id: bt

    signal back
    signal settingsRequested

    // The list of found devices shows, and the adapter searches.
    property bool adding: false
    readonly property bool searching: adding && K.Bluetooth.enabled
    // The device a click here pairs: once it is paired, the page goes back to the paired list.
    property string pairing: ""

    Connections {
        target: K.Bluetooth
        function onPairedDevicesChanged() {
            if (bt.pairing !== "" && K.Bluetooth.pairedDevices.some(d => String(d.address) === bt.pairing)) {
                bt.pairing = "";
                bt.adding = false;
            }
        }
    }

    onSearchingChanged: K.Bluetooth.setSearching(searching)
    Component.onDestruction: if (searching)
        K.Bluetooth.setSearching(false)

    spacing: Sizes.spaceXS

    PageHead {
        title: bt.adding ? "Pair new device" : "Bluetooth"
        action: bt.adding || !K.Bluetooth.available ? "" : K.Bluetooth.enabled ? "Turn off" : "Turn on"
        onBack: {
            if (bt.adding)
                bt.adding = false;
            else
                bt.back();
        }
        onActed: K.Bluetooth.setEnabled(!K.Bluetooth.enabled)
    }

    EmptyState {
        objectName: "btEmpty"
        visible: !K.Bluetooth.enabled || (bt.adding ? K.Bluetooth.foundDevices.length === 0 : K.Bluetooth.pairedDevices.length === 0)
        width: parent.width
        iconName: !K.Bluetooth.available || !K.Bluetooth.enabled ? "bluetooth_disabled" : bt.adding ? "bluetooth_searching" : "bluetooth"
        text: !K.Bluetooth.available ? "No Bluetooth adapter" : !K.Bluetooth.enabled ? "Bluetooth is off" : bt.adding ? "Searching, put the device in pairing mode" : "No paired devices yet"
    }

    Column {
        id: list
        width: parent.width
        visible: K.Bluetooth.enabled
        spacing: Sizes.spaceXXS

        // A device that is found or paired comes in, one that goes leaves.
        KeyedColumn {
            width: parent.width
            source: !K.Bluetooth.enabled ? [] : bt.adding ? K.Bluetooth.foundDevices : K.Bluetooth.pairedDevices
            key: d => d.address
            gap: Sizes.spaceXXS

            delegate: PageRow {
                id: row
                required property var modelData
                objectName: "btRow:" + modelData.address
                text: modelData.name
                description: bt.adding ? (modelData.pairing ? "Pairing…" : "Not paired") : K.Bluetooth.statusText(modelData)
                current: !bt.adding && modelData.connected
                button: !bt.adding && modelData.connected ? "Disconnect" : ""
                clickable: bt.adding ? !modelData.pairing : !modelData.connected && K.Bluetooth.deviceState(modelData) === "disconnected"
                leading: Component {
                    MaterialIcon {
                        name: K.Bluetooth.iconName(row.modelData)
                        size: Sizes.iconL
                        filled: row.current
                    }
                }
                onClicked: {
                    if (bt.adding) {
                        bt.pairing = String(modelData.address);
                        K.Bluetooth.pair(modelData);
                    } else {
                        modelData.connect();
                    }
                }
                onButtonClicked: modelData.disconnect()
            }
        }
    }

    MenuRow {
        visible: !bt.adding && K.Bluetooth.enabled
        objectName: "btPairNew"
        text: "Pair new device"
        more: true
        onClicked: bt.adding = true
    }

    MenuRow {
        text: "Bluetooth settings"
        more: true
        onClicked: bt.settingsRequested()
    }
}
