import QtQuick
import "kit/qs"

// What the desktop menu shows: its rows. Each row hands its command to the state, which runs
// it once the menu has left and let the keyboard go.
MenuPanel {
    id: card

    required property DesktopState state
    // The menu stands on the monitor that was clicked; the other windows hold none.
    property bool main: false

    shown: card.state.shown && card.main
    cfg: Config.motion
    onPresentChanged: if (!present && card.main)
        card.state.finish()

    MenuRow {
        text: "Next wallpaper"
        onClicked: card.state.launch(DriftSession.nextWallpaperCommand, "wallpaper")
    }
    MenuRow {
        visible: Config.online
        text: "Keep this wallpaper"
        onClicked: card.state.keepWallpaper()
    }
    MenuRow {
        separator: true
    }
    MenuRow {
        text: "Wallpaper settings…"
        onClicked: card.state.settings("driftWallpaper")
    }
    MenuRow {
        text: "Dock settings…"
        onClicked: card.state.settings("driftDock")
    }
    MenuRow {
        text: "Display settings…"
        onClicked: card.state.settings("driftDisplays")
    }
    MenuRow {
        separator: true
    }
    MenuRow {
        text: "Open terminal"
        onClicked: card.state.launch(["xdg-terminal-exec"], "terminal")
    }
    MenuRow {
        text: "Drift settings…"
        onClicked: card.state.settings("")
    }
}
