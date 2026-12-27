import QtQuick
import "../../kit/services"
import "media.js" as Med

// drift · Media's data: the player the pill follows and every player there is (kit/services/Media;
// tests hand in their own), the one picked in the popout, and whether the pill shows: after a pause
// it stays `pausedHoldMinutes` minutes, then it is gone.
QtObject {
    id: root

    property var conf: ({})

    property var player: Media.player
    property var players: Media.players
    // The player picked in the popout, by its D-Bus name; it stays picked while it runs.
    property string picked: ""

    readonly property ServiceRef hold: ServiceRef {
        service: Media
        active: true
    }

    readonly property bool playing: !!player && player.isPlaying
    property real pausedAt: 0
    // The hold after a pause ends on the minute (kit/services/Now.qml).
    readonly property real now: Math.max(Now.ms, pausedAt)
    onPlayingChanged: pausedAt = playing ? 0 : Date.now()

    readonly property bool shown: Med.shown(!!player, playing, pausedAt, now, conf.pausedHoldMinutes)
}
