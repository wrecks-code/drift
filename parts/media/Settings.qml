import QtQuick
import "../../kit"
import "defaults.js" as D

// drift · Media: how long the pill stays after a pause and how wide its title gets. Show (full,
// compact, expand on hover) comes from the Behaviour card the app adds (part.json "display").
DriftPage {
    id: page
    store: "driftMedia"
    defaults: D.defaults

    DriftCard {
        title: "Look"
        DriftTitleWidthRow { page: page; key: "titleWidth" }
    }

    DriftCard {
        title: "Paused"
        description: "While a player plays the widget is in the bar; with none it is gone"
        DriftSelect { page: page; key: "pausedHoldMinutes" }
    }
}
