import QtQuick
import "../../kit/qs"

// drift · Media in the Drift bar: while something plays (Players), an icon and the title. A click on
// the icon pauses or plays; the rest of the pill opens the popout (cover, title, artist, position,
// previous / play / next, the player's own volume, the players to pick from).
MediaPill {
    id: root

    readonly property Players mediaData: Players {
        conf: root.conf
    }
    media: mediaData

    readonly property real popoutWidth: Sizes.popoutNormal
    readonly property Component popout: Component {
        Popout {
            look: root.look
            players: root.mediaData.players
            followed: root.mediaData.player
            picked: root.mediaData.picked
            onPick: key => root.mediaData.picked = key
        }
    }
}
