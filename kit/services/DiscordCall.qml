pragma Singleton
import QtQuick
import Quickshell.Io
import "../qs"
import "discordcall.js" as D

// The call in Discord, as drift-voicecall (the Voice Call part) hears it from its plugin there:
// who is in it, who talks, whether the user is muted; and the user's wishes back. Runs while Voice
// Call holds it, one per bar process. `call` is null without a call or a connected client.
RefCounted {
    id: root

    property bool connected: false
    property bool mute: false
    property bool deaf: false
    property var call: null
    // Discord's own mute, pressed without a sound while another app records (drift · Sound,
    // "While an app records"); a mute of the user's own is left alone.
    property bool quiet: false
    // Whether the user was muted when it began.
    property bool ownMute: false
    // Whether the mute came by order(), and what one asked for while quiet: "" | "mute" | "unmute".
    property bool ordered: false
    property string after: ""
    onQuietChanged: {
        if (quiet)
            ownMute = mute || deaf;
        send({ quiet: quiet });
        if (!quiet)
            obey(D.afterQuiet(root));
    }
    onMuteChanged: if (!mute)
        ordered = false

    function send(wish) {
        if (wire.running)
            wire.write(JSON.stringify(wish) + "\n");
    }
    function toggleMute() {
        send({ do: "mute" });
    }
    // For whoever cannot see whether the user is muted: `on` mutes in a call, false takes back only
    // a mute that came this way.
    function order(on) {
        obey(D.order(on, root));
    }
    function obey(now) {
        ordered = now.ordered;
        after = now.after;
        if (now.press)
            toggleMute();
    }
    function toggleDeaf() {
        send({ do: "deafen" });
    }
    function leave() {
        send({ do: "leave" });
    }
    function setVolume(id, percent) {
        send({ do: "volume", id: id, volume: percent });
    }
    // Somebody silent for the user alone, and back to how loud they were.
    property var loud: ({})
    function toggleSilence(id) {
        const now = call?.members.find(m => m.id === id)?.volume ?? 0;
        if (now > 0)
            loud = Object.assign({}, loud, { [id]: now });
        setVolume(id, now > 0 ? 0 : loud[id] ?? 100);
    }

    function take(now) {
        connected = now.connected;
        mute = now.mute;
        deaf = now.deaf;
        call = now.call;
    }

    Watch {
        id: wire
        wanted: root.active
        command: [Paths.tool("drift-voicecall")]
        stdinEnabled: true
        stdout: SplitParser {
            onRead: line => root.take(D.read(line))
        }
        onStarted: root.send({ quiet: root.quiet })
        onExited: root.take(D.NOTHING)
    }
}
