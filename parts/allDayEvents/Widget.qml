import QtQuick
import "../../kit/qs"

// drift · All-Day Events in the Drift bar: today's all-day events (AllDay), hidden without one;
// Next Meeting skips them. A click opens the popout (full titles, a Calendar button, a refresh in
// its heading), a right click the settings.
AllDayPill {
    id: root

    property var bar: null

    readonly property AllDay dayData: AllDay {
        conf: root.conf
    }
    days: dayData

    readonly property real popoutWidth: Sizes.popoutNarrow
    readonly property var popoutActions: [
        { icon: "refresh", text: "Refresh", run: () => root.dayData.refetch() }
    ]
    readonly property Component popout: Component {
        Popout {
            look: root.look
            days: root.dayData
            onOpen: command => root.bar?.launch(command, "calendar")
        }
    }
}
