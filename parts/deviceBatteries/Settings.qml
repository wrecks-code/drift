import QtQuick
import "../../kit"
import "defaults.js" as D

DriftPage {
    id: page
    store: "driftDeviceBatteries"
    defaults: D.defaults

    DriftCard {
        title: "Behaviour"
        DriftNote { text: "A controller shows while it is connected." }
        DriftSegments { page: page; key: "others" }
        DriftSlider { page: page; key: "lowPercent" }
        DriftToggle { page: page; key: "lowAlert" }
    }
}
