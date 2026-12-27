import QtQuick
import "../../kit"
import "defaults.js" as D

DriftPage {
    id: page
    store: "$pid"
    defaults: D.defaults

    DriftCard {
        title: "Look"
        DriftToggle { page: page; key: "muted"; text: "Muted colour"; description: "Greyer text, so it doesn't compete with the time" }
    }
}
