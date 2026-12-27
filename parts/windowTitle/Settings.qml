import QtQuick
import "../../kit"
import "../../kit/qs"
import "defaults.js" as D

DriftPage {
    id: page
    store: "driftWindowTitle"
    defaults: D.defaults

    DriftCard {
        title: "Look"
        DriftSegments {
            page: page
            key: "titleMode"
        }
        DriftTitleWidthRow { page: page; key: "titleWidth" }
        DriftToggle { page: page; key: "showIcon"; description: "In Compact the icon shows either way" }
        DriftToggle { page: page; key: "dimInactive"; description: "The title fades and the icon turns grey" }
    }

    DriftCard {
        title: "Related"
        DriftLink { to: "driftBar" }
    }
}
