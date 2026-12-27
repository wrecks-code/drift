import QtQuick
import "../../kit"
import "../../kit/qs"
import "../privacyIndicator"
import "defaults.js" as D

DriftPage {
    id: page
    store: "driftPrivacyIndicator"
    defaults: D.defaults

    DriftCard {
        title: "Look"
        DriftTiles {
            page: page
            key: "style"
            description: "One icon per kind in use: screen, camera, microphone"
            previewHeight: 62
            preview: Component {
                PrivacyCapsule {
                    look: Ui.barLook
                    variant: parent.option.value
                    items: ["screen", "camera", "mic"]
                    word: "Live"
                    height: 30
                    width: implicitWidth
                }
            }
        }
    }

    DriftCard {
        title: "Related"
        DriftLink { to: "driftScreenshots" }
        DriftLink { to: "driftSound" }
    }
}
