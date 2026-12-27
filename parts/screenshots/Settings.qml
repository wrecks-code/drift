import QtQuick
import "../../kit"
import "../../kit/qs"
import "defaults.js" as D

DriftPage {
    id: page
    store: "driftScreenshots"
    defaults: D.defaults

    DriftCard {
        DriftSegments {
            page: page
            key: "afterShot"
            text: "After a screenshot"
            description: "Saved screenshots go to Pictures/Screenshots"
            options: [
                { label: "Copy only", value: "copy" },
                { label: "Save only", value: "save" },
                { label: "Copy and save", value: "both" }
            ]
        }
        DriftToggle {
            page: page
            key: "recordSound"
            text: "Sound in screen recordings"
            description: "What the speakers play; recordings go to Videos/Recordings"
        }
    }

    DriftCard {
        title: "Related"
        DriftLink { to: "driftPrivacyIndicator" }
        DriftLink { to: "driftSound" }
    }
}
