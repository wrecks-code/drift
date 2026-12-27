import QtQuick
import "../../kit/qs"
import "../../kit/services"

// drift · Device Batteries in the Drift bar: the controller's battery while it is connected, another
// device's when it runs low; the popout lists them all. The data and the warning are the Peripherals service's.
BatteryPill {
    id: root

    property bool popoutOpen: false

    devices: Peripherals.devices

    readonly property ServiceRef peripherals: ServiceRef {
        service: Peripherals
        modules: ["alerts"]
    }
    readonly property real popoutWidth: Sizes.popoutNarrow
    readonly property Component popout: Component {
        Popout {
            devices: root.devices
        }
    }
}
