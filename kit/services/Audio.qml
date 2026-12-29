pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import "audio.js" as A
import "headset.js" as H

// Default output and input, their volume and mute, and the devices to offer (hidden ones left
// out), a Bluetooth headset's mode (music or calls), and the apps that play or record with their own
// volume. Writes only on request (set*, toggle*);
// never on its own.
RefCounted {
    id: root

    readonly property bool ready: Pipewire.ready
    readonly property var sink: Pipewire.defaultAudioSink
    readonly property var source: Pipewire.defaultAudioSource
    // What the user (or Drift) chose; null while that device is gone. WirePlumber keeps it over
    // any device that appears later (parts/sound/bluetoothSwitch.js).
    readonly property var configuredSink: Pipewire.preferredDefaultAudioSink
    readonly property var configuredSource: Pipewire.preferredDefaultAudioSource
    readonly property var nodes: active ? Pipewire.nodes.values : []

    // Bumps whenever the device list changes (bind to it when you hold your own device lists).
    property int deviceRevision: 0
    onNodesChanged: deviceRevision++

    readonly property var sinks: A.devices(nodes, true, ServiceSettings.hiddenOutputs)
    readonly property var sources: A.devices(nodes, false, ServiceSettings.hiddenInputs)
    // { key, name, icon, input, nodes } per app (audio.js apps); appVolume/appMuted read them live.
    readonly property var playingApps: A.apps(nodes, false)
    readonly property var recordingApps: A.apps(nodes, true)

    readonly property real volume: sink?.audio?.volume ?? 0
    readonly property bool muted: sink?.audio?.muted ?? false
    readonly property real micVolume: source?.audio?.volume ?? 0
    readonly property bool micMuted: !source?.audio || source.audio.muted || source.audio.volume === 0
    // The sliders' top (no per-device cap: the old shell's one had no page).
    readonly property int sinkMaxPercent: 100
    readonly property int level: A.level(sink)
    readonly property string iconName: A.iconName(sink)

    // Bluetooth cards with a music and a calls mode (headset.js), read with pw-dump while any
    // node is a Bluetooth one; `headset` is the one behind the output in use, else null.
    property var headsetCards: []
    readonly property var headset: H.cardFor(headsetCards, sink)
    readonly property bool bluetoothAvailable: active && H.anyBluetooth(nodes)
    // Form factor of every device ("headset", "speaker" ...), keyed by device id, for Outputs.kind(node, deviceForms);
    // read with the same pw-dump whenever a node of an unseen device appears.
    property var deviceForms: ({})
    readonly property bool needsDump: bluetoothAvailable || H.unknownDevice(nodes, deviceForms)
    onDeviceRevisionChanged: if (needsDump)
        cardRead.restart()
    onBluetoothAvailableChanged: bluetoothAvailable ? cardRead.restart() : headsetCards = []
    onSinkChanged: if (bluetoothAvailable)
        cardRead.restart()

    signal micAdjusted

    // Volume, mute and properties only arrive for bound nodes; bind the defaults always (while
    // referenced) and the rest so device lists show names and levels.
    PwObjectTracker {
        objects: root.active ? root.nodes.filter(n => n.audio || !n.isStream) : []
    }

    function displayName(node) {
        return A.displayName(node);
    }

    function setSink(node) {
        if (node)
            Pipewire.preferredDefaultAudioSink = node;
    }
    function setSource(node) {
        if (node)
            Pipewire.preferredDefaultAudioSource = node;
    }

    // Percent 0..sinkMaxVolume; the wheel unmutes.
    function setVolume(percent) {
        if (!sink?.audio)
            return;
        sink.audio.muted = false;
        sink.audio.volume = A.clampPercent(percent, sinkMaxPercent, sink.audio.volume);
    }
    function setMicVolume(percent) {
        if (!source?.audio)
            return;
        source.audio.muted = false;
        source.audio.volume = A.clampPercent(percent, 100, source.audio.volume);
        micAdjusted();
    }
    // An app's streams together: its slider sets all of them, mute mutes all of them.
    function appVolume(app) {
        return A.appVolume(app);
    }
    function appMuted(app) {
        return A.appMuted(app);
    }
    function setAppVolume(app, percent) {
        for (const n of app?.nodes ?? []) {
            if (!n.audio)
                continue;
            n.audio.muted = false;
            n.audio.volume = A.clampPercent(percent, 100, n.audio.volume);
        }
    }
    function toggleAppMute(app) {
        setAppMuted(app, !A.appMuted(app));
    }
    function setAppMuted(app, mute) {
        for (const n of app?.nodes ?? []) {
            if (n.audio)
                n.audio.muted = mute;
        }
    }

    function toggleMute() {
        if (sink?.audio)
            sink.audio.muted = !sink.audio.muted;
    }
    function toggleMicMute() {
        if (source?.audio)
            source.audio.muted = !source.audio.muted;
    }

    // "music" or "calls" for the headset behind the output in use. WirePlumber makes the new
    // nodes; the microphone shows in the input list once the calls mode is on.
    function setHeadsetMode(mode) {
        const cmd = H.switchCommand(headset, mode);
        if (!cmd || headset.active === mode || profileSet.running)
            return;
        profileSet.command = cmd;
        profileSet.running = true;
    }

    // Profiles change several nodes at once: read once they settle.
    Timer {
        id: cardRead
        interval: 300
        onTriggered: if (root.needsDump && !dump.running)
            dump.running = true
    }
    Process {
        id: dump
        command: ["pw-dump"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.headsetCards = H.cards(text);
                root.deviceForms = Object.assign({}, root.deviceForms, H.formFactors(text));
            }
        }
    }
    Process {
        id: profileSet
        onExited: cardRead.restart()
    }
}
