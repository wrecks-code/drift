import QtQuick
import "../../kit/qs"
import "../../kit/services"

// drift · Date in the Drift bar. A click opens the month (Popout), with the public holidays
// of drift · Region & Location.
DatePill {
    id: pill
    readonly property real popoutWidth: Sizes.popoutNarrow
    readonly property Component popout: Component {
        Popout {
            look: pill.look
            region: ServiceSettings.holidays
        }
    }
}
