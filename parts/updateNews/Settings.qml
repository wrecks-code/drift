import QtQuick
import "../../kit"
import "defaults.js" as D

DriftPage {
    id: page
    store: "driftUpdateNews"
    defaults: D.defaults

    DriftCard {
        title: "Behaviour"
        DriftSegments {
            page: page
            key: "trigger"
            description: "The popout always lists everything"
        }
        DriftToggle { page: page; key: "showCount" }
        DriftToggle { page: page; key: "systemUpdates"; description: "Packages, Flatpak apps and firmware, counted every 4 hours" }
        DriftToggle { page: page; key: "rebootHint"; description: "Goes away by itself after the next reboot" }
    }

    DriftCard {
        title: "Related"
        DriftLink { to: "driftUpdates" }
    }
}
