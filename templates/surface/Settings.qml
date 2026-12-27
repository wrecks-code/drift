import QtQuick
import "../../kit"
import "defaults.js" as D

// Only what is specific to $human; motion and look are shared (Appearance).
DriftPage {
    id: page
    store: "$pid"
    defaults: D.defaults

    DriftCard {
        title: "Look"
        DriftSegments { page: page; key: "size"; text: "Size"; options: [{ label: "Small", value: "small" }, { label: "Normal", value: "normal" }, { label: "Large", value: "large" }] }
    }

    DriftCard {
        title: "Related"
        DriftLink { to: "driftStyle" }
    }
}
