import QtQuick
import "../../kit"
import "defaults.js" as D

// Only what is specific to the switcher; motion and look are shared (Appearance).
DriftPage {
    id: page
    store: "driftSwitcher"
    defaults: D.defaults

    DriftCard {
        title: "Behaviour"
        DriftSegments {
            page: page
            key: "scope"
            description: "The windows of the monitor under the pointer, or of all"
        }
    }

    DriftCard {
        title: "Look"
        DriftSizeRow { page: page; key: "size"; description: "Height of the window previews" }
        DriftToggle { page: page; key: "titles"; description: "Under each preview, next to the app icon" }
        DriftToggle { page: page; key: "livePreviews"; description: "Off: one picture when it opens, less GPU work" }
    }

    DriftCard {
        title: "Related"
        DriftLink { to: "driftStyle" }
    }
}
