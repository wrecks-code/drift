import QtQuick
import "../../kit"
import "defaults.js" as D

DriftPage {
    id: page
    store: "driftKeyboardLayout"
    defaults: D.defaults

    DriftCard {
        title: "Related"
        DriftLink { to: "driftInput"; description: "Which layouts there are and the key that switches them" }
    }
}
