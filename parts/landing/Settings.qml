import QtQuick
import "../../kit"
import "defaults.js" as D

// Landing runs inside the launcher; search, most-used row and results are the launcher's, look is Appearance.
DriftPage {
    id: page
    store: "driftLanding"
    defaults: D.defaults


    DriftCard {
        title: "Behaviour"
        DriftToggle { page: page; key: "showOnEmpty"; description: "Search, favourites and side windows instead of a bare wallpaper" }
        DriftToggle { page: page; key: "afterClose"; visible: page.v("showOnEmpty") }
        DriftToggle { page: page; key: "onPointer"; visible: page.v("showOnEmpty"); description: "Only if that screen's workspace is empty" }
        DriftToggle { page: page; key: "toLastWorkspace"; visible: page.v("showOnEmpty"); description: "When you move a screen's last window away" }
        DriftToggle { page: page; key: "recentPicks"; visible: page.v("showOnEmpty"); description: "At most 5, below the search field" }
    }

    DriftCard {
        title: "Windows from the side screens"
        visible: page.v("showOnEmpty")
        description: "Click one to move it onto this workspace"
        DriftSegments { page: page; key: "sideScreens" }
        DriftSegments { page: page; key: "cardStyle"; visible: page.v("sideScreens") !== "off" }
        DriftSegments { page: page; key: "order"; visible: page.v("sideScreens") !== "off" }
    }

    DriftCard {
        title: "Related"
        DriftLink { to: "driftLauncher" }
        DriftLink { to: "driftStyle" }
    }
}
