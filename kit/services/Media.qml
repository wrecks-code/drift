pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Services.Mpris
import "media.js" as Med

// The media player the OSD follows (playing beats paused; a paused one stays until something
// else plays) and the players the notifications check. The media keys run playerctl
// (hypr/drift/binds.lua), not this.
RefCounted {
    id: root

    readonly property var players: active ? Mpris.players.values.filter(p => p.dbusName !== "org.mpris.MediaPlayer2.playerctld") : []
    property string activeKey: ""
    readonly property var player: players.find(p => p.dbusName === activeKey) ?? null


    function plain(p) {
        return {
            key: p.dbusName,
            identity: p.identity,
            playing: p.isPlaying,
            stopped: p.playbackState === MprisPlaybackState.Stopped,
            canControl: p.canControl
        };
    }
    function resolve() {
        activeKey = Med.pick(players.map(plain), activeKey, ServiceSettings.lastPlayerIdentity);
        // The player that plays is the one to come back to after a restart.
        if (player?.isPlaying)
            ServiceSettings.remember("lastPlayerIdentity", player.identity);
    }

    // Re-pick when the list or any player's playback state changes.
    readonly property string fingerprint: players.map(p => p.dbusName + ":" + p.playbackState + ":" + p.canControl).join(",")
    onFingerprintChanged: resolve()
}
