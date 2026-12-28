pragma Singleton
import QtQuick
import Quickshell.Io
import "audio.js" as A

// How loud system sounds are: the notification sound and what other programs play as one (PipeWire's
// role Notification, "System Sounds" in pavucontrol). WirePlumber keeps the volume and gives it to
// each sound as it starts, so it holds for the next one. `play()` is for Drift's own. Once a change has
// settled, the message sound plays at the new volume.
RefCounted {
    id: root

    property real volume: 1
    property bool muted: false

    function setVolume(percent) {
        put(A.clampPercent(percent, 100, volume), false);
    }
    function toggleMute() {
        put(volume, !muted);
    }

    // A sound file as a system sound; none while muted or while one still plays.
    readonly property string message: "/usr/share/sounds/freedesktop/stereo/message.oga"
    function play(file) {
        if (muted || volume === 0 || player.running)
            return;
        player.command = A.playCommand(file, volume);
        player.running = true;
    }

    function put(v, mute) {
        volume = v;
        muted = mute;
        waiting = true;
        write();
        sample.restart();
    }
    // One write at a time; a drag's steps in between are left out, its last one never.
    property bool waiting: false
    function write() {
        if (!waiting || writer.running)
            return;
        waiting = false;
        writer.command = A.systemSoundsCommand(volume, muted);
        writer.running = true;
    }
    Process {
        id: writer
        onExited: root.write()
    }

    Watch {
        command: ["pw-metadata", "-n", "route-settings", "-m"]
        wanted: root.active
        stdout: SplitParser {
            onRead: line => {
                const s = A.systemSounds(line);
                // Own steps come back late: the newest one is already here.
                if (!s || root.waiting || writer.running)
                    return;
                root.volume = s.volume;
                root.muted = s.muted;
            }
        }
    }

    Timer {
        id: sample
        interval: 350
        onTriggered: {
            player.running = false;
            root.play(root.message);
        }
    }
    Process {
        id: player
    }
}
