import QtQuick
import Quickshell
import "../../kit"
import "defaults.js" as D

// Only what is specific to the OSD; motion and look are shared (Appearance).
DriftPage {
    id: page
    store: "driftOsd"
    defaults: D.defaults
    readonly property DriftApply applier: DriftApply { page: page }

    // What moves or resizes the card shows it while it changes, on this window's monitor.
    readonly property string place: [v("position"), v("raise"), v("size")].join()
    property bool loaded: false
    onPlaceChanged: {
        if (loaded)
            Quickshell.execDetached(["qs", "-c", "osd", "ipc", "call", "osd", "preview", page.Screen.name]);
    }
    Component.onCompleted: loaded = true

    DriftCard {
        title: "Behaviour"
        DriftSegments { page: page; key: "staySeconds" }
        DriftToggle { page: page; key: "showTrackChanges"; description: "The player's icon, title and artist; never over fullscreen" }
    }

    DriftCard {
        title: "Show on"
        DriftMonitors { page: page; key: "monitors" }
        DriftSegments { page: page; key: "position" }
        DriftSlider { page: page; key: "raise"; description: "How far up from the bottom edge"; visible: page.v("position") === "bottom" }
        DriftAction { command: ["qs", "-c", "osd", "ipc", "call", "osd", "preview", page.Screen.name]; iconName: "visibility"; text: "Show a preview"; description: "A sample popup on this monitor" }
    }

    DriftCard {
        title: "Look"
        DriftSizeRow { page: page; key: "size" }
    }

    DriftCard {
        title: "Keys"
        description: "How far one press of the volume and brightness keys goes"
        DriftSegments { page: page; key: "volumeStep" }
        DriftSegments { page: page; key: "brightnessStep" }
    }

    DriftCard {
        title: "Related"
        DriftLink { to: "driftSound" }
        DriftLink { to: "driftStyle" }
    }
}
