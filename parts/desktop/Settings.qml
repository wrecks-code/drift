import QtQuick
import "../../kit"
import "defaults.js" as D

// Only the switch at the top (PageSwitch): the menu has nothing to set.
DriftPage {
    id: page
    store: "driftDesktop"
    defaults: D.defaults

    DriftCard {
        title: "Related"
        DriftLink { to: "driftWallpaper"; description: "The picture the menu changes or keeps" }
    }
}
