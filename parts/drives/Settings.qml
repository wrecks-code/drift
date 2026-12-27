import QtQuick
import "../../kit"
import "defaults.js" as D

// Only the switch at the top (PageSwitch): udiskie has nothing to set.
DriftPage {
    id: page
    store: "driftDrives"
    defaults: D.defaults

    DriftCard {
        title: "Related"
        DriftLink { to: "driftDiskSpace"; description: "How full the drives are, in the bar" }
    }
}
