import QtQuick
import Quickshell
import Quickshell.Hyprland
import "kit/qs"
import "kit/services"
import "kit/services/audio.js" as A
import "kit/services/outputs.js" as Outputs
import "player.js" as Player

// Everything the popup reacts to. Each source calls `popup({ kind, level, flag, value, label,
// title, app, text })`: a bar when value >= 0 (`from`: the value before, where it starts; named by the app's `title`, else `label`; `app` is
// the id its icon is looked up by), else the text alone.
Item {
    id: root

    signal popup(var data)

    ServiceRef {
        service: Audio
    }
    ServiceRef {
        service: Media
    }
    // The focused monitor for the brightness keys, by the one rule (kit/qs/hypr.js focused).
    HyprMonitors {
        id: monitors
        events: true
    }

    // ---- system volume, mute, output ----

    // New devices report their values a moment after they become the default.
    property bool armed: false
    Timer {
        id: settle
        running: true
        interval: 600
        onTriggered: root.armed = true
    }
    function disarm() {
        armed = false;
        settle.restart();
    }

    property var lastSink: null
    readonly property var sink: Audio.sink
    onSinkChanged: {
        if (armed && lastSink && sink && sink !== lastSink)
            popup({
                kind: Outputs.kind(sink, Audio.deviceForms),
                level: 2,
                value: -1,
                text: Audio.displayName(sink)
            });
        if (sink)
            lastSink = sink;
        disarm();
    }
    readonly property var source: Audio.source
    onSourceChanged: disarm()

    // One change, one card: a volume card within this time of one from the other source (system or
    // player) is an echo of it (player.js).
    property var lastVolume: null
    function volumeCard(source, d) {
        const now = Date.now();
        if (Player.echo(lastVolume, source, now, 500))
            return;
        lastVolume = { source: source, at: now };
        popup(d);
    }

    // Not readonly: a test puts its own values here.
    property int percent: Math.round(Audio.volume * 100)
    property bool muted: Audio.muted
    // The percent before, kept also while nothing shows.
    property int lastPercent: 0
    onPercentChanged: volume()
    onMutedChanged: volume()
    function volume() {
        const before = lastPercent;
        lastPercent = percent;
        if (armed)
            volumeCard("system", {
                kind: Outputs.kind(Audio.sink, Audio.deviceForms),
                level: Audio.level,
                value: percent / Audio.sinkMaxPercent,
                from: before / Audio.sinkMaxPercent,
                label: "Volume",
                text: muted ? "Muted" : percent + "%",
                flag: muted
            });
    }
    // A volume key or the bar's wheel (`dir` 1 or -1), told before the step: only one that changes
    // nothing shows its card from here, any other step's comes with the change.
    function volumeStep(dir) {
        if (A.atEnd(percent, Audio.sinkMaxPercent, muted, dir))
            volume();
    }

    // Mic level changes don't show: auto gain would pop it up all the time.
    readonly property bool micOff: Audio.source?.audio?.muted ?? false
    onMicOffChanged: if (armed)
        popup({
            kind: "mic",
            flag: micOff,
            value: -1,
            text: micOff ? "Microphone off" : "Microphone on"
        })

    // ---- the media player's own volume ----

    // The followed player (a test puts a stand-in here).
    property var player: Media.player
    readonly property int playerPercent: player?.volumeSupported ? Math.round(player.volume * 100) : -1
    property bool playerArmed: false
    Timer {
        id: playerSettle
        interval: 600
        onTriggered: root.playerArmed = true
    }
    onPlayerChanged: {
        playerArmed = false;
        playerSettle.restart();
    }
    // The desktop entries load on the first look: before the first card, not during it.
    Component.onCompleted: DesktopEntries.applications.values.length
    property int lastPlayerPercent: 0
    onPlayerPercentChanged: playerVolume()
    function playerVolume() {
        const before = Math.max(0, lastPlayerPercent);
        lastPlayerPercent = playerPercent;
        if (!playerArmed || playerPercent < 0)
            return;
        const who = Player.who(player, DesktopEntries.applications.values);
        volumeCard("player", {
            kind: "speaker",
            level: playerPercent === 0 ? 0 : 2,
            value: playerPercent / 100,
            from: before / 100,
            label: "Player volume",
            title: who.title,
            app: who.app,
            text: playerPercent + "%"
        });
    }
    // The same for the player's volume keys.
    function playerVolumeStep(dir) {
        if (A.atEnd(playerPercent, 100, false, dir))
            playerVolume();
    }

    // A track change: the player's icon, title and artist, once per track. The key is
    // remembered also when nothing shows, so the first track of a player never pops up later.
    property string lastTrack: ""
    readonly property string trackKey: Player.trackKey(player)
    onTrackKeyChanged: {
        const show = Player.showsTrack({
            enabled: Config.conf.showTrackChanges,
            armed: playerArmed,
            playing: !!player?.isPlaying,
            fullscreen: FullscreenMonitors.on(monitors.focused),
            title: player?.trackTitle ?? "",
            key: trackKey,
            last: lastTrack
        });
        lastTrack = trackKey;
        if (!show)
            return;
        const who = Player.who(player, DesktopEntries.applications.values);
        popup({
            kind: "track",
            value: -1,
            label: who.title,
            app: who.app,
            title: player.trackTitle,
            artist: player.trackArtist ?? ""
        });
    }

    // ---- brightness and keyboard light keys: no events exist for them, so Drift does the step ----

    property bool brightnessUsed: false
    property int pending: 0
    property int keyboardPending: 0
    property string device: ""
    // Held from a key until the popup is gone, not for the rest of the session: the next key
    // reads the value again (the popup never shows an old one).
    ServiceRef {
        service: Brightness
        active: root.brightnessUsed
    }
    Timer {
        id: release
        interval: (Config.conf.staySeconds + 1) * 1000
        onTriggered: {
            root.brightnessUsed = false;
            root.pending = 0;
            root.keyboardPending = 0;
            fresh.stop();
        }
    }
    // A value this fresh is stepped from directly; an older one is read again first.
    Timer {
        id: fresh
        interval: 5000
    }
    // `dir` 1 or -1, one step of drift · OSD → Keys (brightnessStep, also the keys' own while the
    // OSD is off: hypr/drift/binds.lua).
    function brightness(dir) {
        pending += dir * Config.conf.brightnessStep;
        brightnessUsed = true;
        release.restart();
        const screen = monitors.focused;
        if (fresh.running)
            applyBrightness();
        else if (Brightness.ready)
            Brightness.read(Brightness.forScreen(screen));
    }
    // A laptop's own panel is a backlight; DDC never names it. Any other screen waits for a scan
    // that runs (a monitor just plugged in): its bus may be new.
    function builtIn(screen) {
        return /^(eDP|LVDS|DSI)-/.test(screen);
    }
    function applyBrightness() {
        const screen = monitors.focused;
        if (!pending || (!Brightness.ready && !builtIn(screen)))
            return;
        device = Brightness.forScreen(screen);
        const now = Brightness.percent(device);
        if (now < 0)
            return;
        const next = Math.max(1, Math.min(100, now + pending));
        pending = 0;
        Brightness.setPercent(device, next);
        fresh.restart();
        release.restart();
        popup({
            kind: "sun",
            level: next < 34 ? 1 : (next < 67 ? 2 : 3),
            value: next / 100,
            from: now / 100,
            label: "Brightness",
            text: next + "%"
        });
    }

    // The keyboard light: a few levels (0..max), one level a press.
    function keyboardLight(dir) {
        keyboardPending += dir;
        brightnessUsed = true;
        release.restart();
        if (Brightness.ready) {
            Brightness.readBacklights(true);
            applyKeyboard();
        }
    }
    function applyKeyboard() {
        const d = Brightness.devices.find(x => x.class === "leds");
        if (!keyboardPending || !d || !(d.max > 0) || Brightness.percent(d.id) < 0)
            return;
        const now = Math.round(Brightness.percent(d.id) / 100 * d.max);
        const next = Math.max(0, Math.min(d.max, now + keyboardPending));
        keyboardPending = 0;
        // apply, not setPercent: the keyboard light never becomes the default device.
        Brightness.apply(d.id, next / d.max * 100);
        release.restart();
        popup({
            kind: "keyboard",
            level: next === 0 ? 0 : Math.min(3, Math.ceil(next / d.max * 3)),
            value: next / d.max,
            from: now / d.max,
            label: "Keyboard light",
            text: next === 0 ? "Off" : Math.round(next / d.max * 100) + "%"
        });
    }
    Connections {
        target: Brightness
        enabled: root.brightnessUsed
        function onUpdated() {
            root.applyBrightness();
            root.applyKeyboard();
        }
    }

    // ---- Caps Lock, Num Lock ----

    // Bound to the keys in hypr/drift/binds.lua; hyprctl tells which keyboard changed.
    property var locks: null
    function checkLocks() {
        devices.run();
    }
    HyprQuery {
        id: devices
        what: ["devices"]
        running: true
        onDone: r => {
            if (!r)
                return;
            const before = root.locks;
            root.locks = r.devices.keyboards.reduce((all, k) => Object.assign(all, { [k.name]: k }), {});
            for (const k of before ? r.devices.keyboards : []) {
                for (const [key, name] of [["capsLock", "Caps Lock"], ["numLock", "Num Lock"]]) {
                    if (before[k.name] && before[k.name][key] !== k[key]) {
                        root.popup({
                            kind: "keyboard",
                            value: -1,
                            text: name + (k[key] ? " on" : " off")
                        });
                        return;
                    }
                }
            }
        }
    }

    // ---- keep awake (the bar reports it) ----

    function awake(on) {
        popup({
            kind: "cafe",
            value: -1,
            text: on ? "Keep awake on" : "Keep awake off"
        });
    }
}
