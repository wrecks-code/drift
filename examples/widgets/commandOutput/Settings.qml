import QtQuick
import qs.kit

DriftPage {
    id: page

    DriftCard {
        title: "Run"
        DriftText { page: page; key: "command"; text: "Command"; description: "As typed in a terminal; the first line it prints goes on the bar" }
        DriftSlider { page: page; key: "everyMinutes"; text: "Every"; minimum: 1; maximum: 120; unit: "min" }
    }
}
