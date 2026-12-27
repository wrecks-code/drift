import QtQuick
import "kit"
import "kit/qs"
import "parts/keys"
import "parts/keys/keys.js" as K
import "parts/region"
import "parts/region/defaults.js" as RegionD

// Settings → Welcome: what someone needs on the first login, shown once after a new install
// (bin/drift-session, while `drift install`'s mark is there) and again with `drift settings welcome`.
// It has no line in the side list. The keys are the ones Hyprland has right now (`drift keys`).
Column {
    id: page

    required property var shell
    property var binds: []
    readonly property DriftHelper query: DriftHelper {
        command: [Paths.tool("drift"), "keys", "--json"]
        quiet: true
        onAnswered: data => page.binds = data.binds ?? []
    }
    readonly property DriftPage region: DriftPage {
        store: "driftRegion"
        defaults: RegionD.defaults
    }

    width: parent?.width ?? 0
    spacing: Ui.spaceL

    // One thing to know with the keys that do it; `names`: what `drift keys` calls it.
    component KeyRow: DriftRow {
        id: row
        property var names: []
        readonly property var combos: K.capsOf(page.binds, names)

        KeyCaps {
            visible: row.combos.length > 0
            anchors.verticalCenter: parent.verticalCenter
            maxWidth: Math.max(120, row.width * 0.45)
            combos: row.combos
        }
        DriftLabel {
            visible: page.query.loaded && row.combos.length === 0
            anchors.verticalCenter: parent.verticalCenter
            text: "No key"
            color: Ui.surfaceVariantText
        }
    }

    DriftCard {
        title: "Getting around"

        KeyRow {
            objectName: "welcomeLauncher"
            iconName: "search"
            text: "Launcher"
            description: "Apps, files, sums and the web: open it and type"
            names: K.LAUNCHER
        }
        KeyRow {
            objectName: "welcomeSettings"
            iconName: "settings"
            text: "Settings"
            description: "This window"
            names: K.SETTINGS
        }
        KeyRow {
            objectName: "welcomeKeys"
            iconName: "keyboard"
            text: "Every key"
            description: "Look one up, or change it"
            names: K.OVERVIEW
            clickable: true
            showChevron: true
            onClicked: page.shell.open("driftKeys")
        }
        DriftLink {
            objectName: "welcomeWallpaper"
            to: "driftWallpaper"
            text: "Pick a wallpaper"
            description: "One of your pictures, or new ones from the web"
        }
    }

    DriftCard {
        title: "Where you are"

        DriftToggleRow {
            objectName: "welcomeAuto"
            width: parent ? parent.width : 0
            text: Parts.declared("driftRegion", "autoLocation").label ?? ""
            description: "Asks ipinfo.io where your internet address is"
            checked: place.automatic
            onEdited: on => place.setAutomatic(on)
        }
        PlaceRows {
            id: place
            page: page.region
        }
    }

    Item {
        width: parent.width
        height: done.height

        PillButton {
            id: done
            objectName: "welcomeDone"
            anchors.right: parent.right
            size: "l"
            on: true
            text: "Done"
            onClicked: page.shell.closeRequested()
        }
    }
}
