import QtQuick
import "../../kit/bar"
import "../../kit/qs"

// drift · Device Batteries' popout: every device with a battery, a row each.
PopoutColumn {
    id: popout

    property var devices: []

    EmptyState {
        visible: popout.devices.length === 0
        width: parent.width
        iconName: "battery_unknown"
        text: "No device with a battery"
    }
    DeviceRows {
        width: parent.width
        devices: popout.devices
    }
}
