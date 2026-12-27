import QtQuick
import "../../kit"
import "../../kit/qs"
import "defaults.js" as D

// drift · Time: what belongs to the widget. The time format of all of Drift (12 h or 24 h) is on
// Region & Location.
DriftPage {
    id: page
    store: "driftTime"
    defaults: D.defaults

    DriftCard {
        title: "Look"
        DriftToggle { page: page; key: "showSeconds" }
    }

    DriftCard {
        title: "Related"
        DriftLink { to: "driftRegion"; description: "Time format: 12 h or 24 h" }
        DriftLink { to: "driftDate" }
    }
}
