import QtQuick
import "../../kit"
import "../../kit/qs"
import "defaults.js" as D

// Games: Drift's Hyprland handling for every game (hypr/drift/games.lua). Hyprland can't read the
// settings store, so every change runs `drift apply --reload`: it writes
// ~/.config/drift/games-settings.lua. What names one game or tool stays in the user's own config.
DriftPage {
    id: page
    store: "driftGames"
    defaults: D.defaults

    readonly property DriftApply applier: DriftApply { page: page }
    readonly property bool on: page.v("enabled") === true

    DriftCard {
        title: "Behaviour"
        description: "Windows count as games when Steam, Proton or Lutris started them"

        DriftToggle {
            page: page
            key: "enabled"
            description: "Drift's Hyprland rules for games; off: games are plain windows"
        }
        DriftToggle {
            page: page
            key: "focusedGameFirst"
            visible: page.on
            description: "Background work yields to it when the CPU is full"
        }
        DriftToggle {
            page: page
            key: "wineTray"
            visible: page.on
            description: "Launchers' and tools' tray icons show in the bar"
        }
    }

    DriftCard {
        title: "Workspaces"
        description: "Where games and the Steam client open"
        visible: page.on

        DriftToggle {
            page: page
            key: "ownWorkspace"
            description: "A fresh workspace, fullscreen, gone again when the game quits"
        }
        DriftToggle {
            page: page
            key: "steamWorkspace"
            description: "Separate from the games; its other windows float"
        }
        DriftMonitors {
            id: monitor
            page: page
            key: "monitor"
            single: true
            visible: page.v("ownWorkspace") || page.v("steamWorkspace")
            text: "Monitor"
            description: monitor.storedMissing ? "The chosen monitor is not connected: they go to the focused one" : "Where those workspaces go"
        }
    }

    DriftCard {
        title: "Related"
        DriftLink { to: "driftWorkspaces"; description: "The block of workspace ids a monitor has" }
    }
}
