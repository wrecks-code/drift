pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Wayland
import "../../kit/qs"
import "../../kit/services"

// The apps the volume popout lists: the ones that play, and the ones that played before, are
// still open and are silent now (a browser gives its sound up while a video is paused, and
// PipeWire knows nothing of it then). A silent one keeps its last volume; one set meanwhile is
// given to the app when it plays again. One per bar process, not per monitor; kept over a restart in
// session.json `playedApps`.
Singleton {
    id: root

    // [{ key, name, icon, volume, muted, wanted }], newest first; `wanted`: set while it was silent.
    property var played: []
    property bool loaded: false
    readonly property int most: 24

    readonly property ServiceRef audioRef: ServiceRef {
        service: Audio
    }

    readonly property var stored: DriftSession.value("playedApps", null)
    onStoredChanged: {
        if (loaded || !Array.isArray(stored))
            return;
        loaded = true;
        played = played.concat(stored.filter(a => a?.key && !played.some(p => p.key === a.key)));
    }

    readonly property var now: Audio.playingApps.map(a => ({
                key: a.key,
                name: a.name,
                icon: a.icon,
                volume: Audio.appVolume(a),
                muted: Audio.appMuted(a),
                ready: a.nodes.every(n => n.ready)
            }))
    // After the change is through: giving a volume changes `now` again.
    onNowChanged: Qt.callLater(note)

    function note() {
        let next = played;
        for (const a of now) {
            const old = next.find(p => p.key === a.key);
            if (!a.ready)
                continue;
            if (old?.wanted) {
                if (!settle.running) {
                    give();
                    settle.start();
                }
                continue;
            }
            if (old && old.volume === a.volume && old.muted === a.muted)
                continue;
            next = [{ key: a.key, name: a.name, icon: a.icon, volume: a.volume, muted: a.muted }].concat(next.filter(p => p.key !== a.key)).slice(0, most);
        }
        if (next !== played)
            put(next);
    }
    function put(next) {
        played = next;
        loaded = true;
        save.restart();
    }

    // What was set while an app was silent, to the app that plays again; once more after WirePlumber
    // has put its own last volume there.
    function give() {
        for (const a of Audio.playingApps) {
            const p = played.find(p => p.key === a.key && p.wanted);
            if (!p)
                continue;
            Audio.setAppVolume(a, p.volume * 100);
            for (const n of a.nodes)
                if (n.audio)
                    n.audio.muted = p.muted;
        }
    }
    Timer {
        id: settle
        interval: 250
        onTriggered: {
            root.give();
            root.put(root.played.map(p => p.wanted && Audio.playingApps.some(a => a.key === p.key) ? Object.assign({}, p, { wanted: false }) : p));
        }
    }
    Timer {
        id: save
        interval: 1000
        onTriggered: DriftSession.set("playedApps", root.played)
    }

    // An app is open while one of its windows is.
    function isOpen(app) {
        const name = app.name.toLowerCase();
        const entry = AppLookup.resolveEntry(app.key, app.name, 0);
        return ToplevelManager.toplevels.values.some(t => {
            const id = (t.appId ?? "").toLowerCase();
            return id !== "" && (id === app.key || id === name || id.startsWith(app.key + "-") || (!!entry && AppLookup.resolveEntry(t.appId, "", 0)?.id === entry.id));
        });
    }

    // [{ key, name, icon, silent, … }] by name, so an app keeps its place when it falls silent.
    function listed() {
        const playing = Audio.playingApps;
        const silent = played.filter(p => !playing.some(a => a.key === p.key) && isOpen(p));
        return playing.concat(silent.map(p => Object.assign({ silent: true }, p))).sort((a, b) => a.name.localeCompare(b.name));
    }
    function volume(app) {
        return app?.silent ? app.volume : Audio.appVolume(app);
    }
    function muted(app) {
        return app?.silent ? app.muted : Audio.appMuted(app);
    }
    function want(app, change) {
        put(played.map(p => p.key === app.key ? Object.assign({}, p, change, { wanted: true }) : p));
    }
    function setVolume(app, v) {
        if (app.silent)
            want(app, { volume: v, muted: false });
        else
            Audio.setAppVolume(app, v * 100);
    }
    function toggleMute(app) {
        if (app.silent)
            want(app, { muted: !app.muted });
        else
            Audio.toggleAppMute(app);
    }
}
