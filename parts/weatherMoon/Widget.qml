import QtQuick
import "../../kit/qs"
import "../../kit/services"

// drift · Weather & Moon in the Drift bar: a click opens one popout, the weather above, the moon
// and tonight's sky below; its heading fetches the weather again.
WeatherPill {
    id: root

    property var bar: null
    readonly property WeatherMoon weatherData: WeatherMoon {
        conf: root.conf
        look: root.look
    }

    weather: weatherData

    readonly property real popoutWidth: Sizes.popoutNormal
    readonly property var popoutActions: [
        { icon: "refresh", text: "Refresh", run: () => Weather.refresh(true) }
    ]
    readonly property Component popout: Component {
        PopoutColumn {
            Popout {
                width: parent.width
                look: root.look
                weather: root.weatherData
                onOpenRegion: root.bar?.strip.openPage("driftRegion")
            }
            PopoutDivider {}
            SkyPopout {
                width: parent.width
                look: root.look
                weather: root.weatherData
            }
        }
    }
}
