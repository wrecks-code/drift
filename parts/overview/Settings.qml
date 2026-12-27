import QtQuick
import "../../kit"
import "defaults.js" as D

// Defaults live in defaults.js, which ~/.config/quickshell/overview/ links and reads too.
// The overview reads settings.json live, so the next Super+Tab shows every change.
DriftPage {
    id: page
    store: "driftOverview"

    defaults: D.defaults


    DriftCard {
        title: "Show on"
        DriftMonitors {
            page: page
            key: "monitors"
            modes: ["focused", "all"]
            description: "Under the pointer, or each monitor with its own workspaces"
        }
    }

    DriftCard {
        title: "Look"
        DriftSlider { page: page; key: "cardSize"; description: "Card height in % of the screen; many workspaces make the cards smaller" }
        DriftToggle { page: page; key: "livePreviews"; description: "Off: one picture when it opens, less GPU work" }
        DriftToggle { page: page; key: "appIcons"; description: "Off: only on windows that have no picture yet" }
        DriftToggle { page: page; key: "wallpaper"; description: "Off: the panel colour from Appearance" }
        DriftToggle { page: page; key: "numbers"; description: "1, 2, 3 … left of each card, like the workspace keys" }
        DriftAction {
            text: "Show"
            description: "Opens the overview on this monitor; Escape closes it"
            iconName: "visibility"
            command: ["qs", "-c", "overview", "ipc", "call", "overview", "toggle"]
        }
    }

    DriftCard {
        title: "Related"
        DriftLink { to: "driftStyle" }
        DriftLink { to: "driftWallpaper" }
    }
}
