import QtQuick
import Quickshell.Hyprland
import "../../kit/services"
import "../../kit/qs"
import "../../kit/qs/settings.js" as DS
import "quick.js" as Q
import "../../kit/services/audio.js" as A
import "../../kit/services/outputs.js" as Outputs
import "../diskSpace/defaults.js" as DiskD
import "../sound/defaults.js" as SoundD
import "../sound/quickSwitch.js" as QS
import "../../kit/bar/units.js" as Units

// drift · Quick Settings' data: which groups show, what each draws, the audio quick switch and
// the wheel. From the kit services; what only the host's shell knows comes in as `session`
// ({ doNotDisturb, idleInhibited }). Shared by the pill and
// the output list. The host listens to `volumeStepped` / `micStepped` for its own feedback
// (the volume sound, the mic OSD).
Item {
    id: root

    // DS.read(<stored settings>, defaults.js), done by the host.
    property var conf: ({})
    property var session: ({ doNotDisturb: false, idleInhibited: false })
    // The bar's screen (Hyprland output name): its monitor's brightness.
    property string screenName: ""

    signal volumeStepped
    signal micStepped

    readonly property var order: Q.order(conf.order)
    readonly property var visibleGroups: order.filter(id => isGroupVisible(id))

    // Quick Settings' sections and tiles in their order, each with whether the settings show it
    // ([{ id, shown }]; a hidden one leaves no gap).
    readonly property var sections: Q.sections(conf.sectionOrder).map(id => ({ id: id, shown: Q.shown(conf, Q.SECTIONS, id) }))
    readonly property var tiles: Q.tiles(conf.tileOrder).map(id => ({ id: id, shown: Q.shown(conf, Q.TILES, id) }))

    // The drives Quick Settings shows (drives.js: chosen).
    readonly property var disks: conf.drives
    // Disk Space's warning line: from it on a drive's figure is bold here too.
    readonly property int diskThreshold: DS.read(DriftSettings.store("driftDiskSpace"), DiskD.defaults).threshold

    function isGroupVisible(id) {
        switch (id) {
        case "network":
            return conf.showNetworkIcon && Network.available;
        case "vpn":
            return conf.showVpnIcon && Network.vpnAvailable && Network.vpnConnected;
        case "bluetooth":
            return conf.showBluetoothIcon && Bluetooth.available && Bluetooth.enabled;
        case "audio":
            return conf.showAudioIcon;
        case "microphone":
            return conf.showMicIcon;
        case "brightness":
            return conf.showBrightnessIcon && Brightness.available && brightnessDevice !== "";
        case "battery":
            return conf.showBatteryIcon && Power.batteryAvailable;
        case "idleInhibitor":
            return conf.showIdleInhibitorIcon && !!session?.idleInhibited;
        case "doNotDisturb":
            return conf.showDoNotDisturbIcon && !!session?.doNotDisturb;
        }
        return false;
    }

    // ---- state per group, as a Quick Settings button has it ----

    // "wifi" | "ethernet" | "connecting" | "off"
    readonly property string networkKind: Network.kind === "disconnected" ? "off" : Network.kind
    readonly property string outputKind: Outputs.kind(Audio.sink, Audio.deviceForms)
    readonly property string brightnessDevice: Brightness.forScreen(screenName)
    readonly property real brightnessPercent: Brightness.percent(brightnessDevice)
    readonly property string brightnessIconName: Brightness.iconName(brightnessDevice)

    // The Glyph for a group: { kind, level, value, variant, flag, busy, warn }.
    function glyph(id) {
        switch (id) {
        case "network":
            return { kind: networkKind, level: Network.wifiBars };
        case "vpn":
            return { kind: "vpn" };
        case "bluetooth":
            return { kind: "bluetooth", value: Bluetooth.lowestBattery, variant: conf.bluetoothBattery, flag: Bluetooth.connected, busy: Bluetooth.connecting };
        case "audio":
            return { kind: outputKind, level: Audio.level };
        case "microphone":
            return { kind: "mic", flag: Audio.micMuted };
        case "brightness":
            return { kind: Q.brightnessKind(brightnessIconName), level: Q.brightnessLevel(brightnessIconName) };
        case "battery":
            return { kind: "battery", value: Power.level / 100, flag: Power.charging || Power.pluggedIn, warn: Power.low && !Power.charging };
        case "idleInhibitor":
            return { kind: "cafe" };
        case "doNotDisturb":
            return { kind: "dnd" };
        }
        return { kind: "" };
    }

    // Material names as a Quick Settings button picks them (the Material family).
    function materialName(id) {
        switch (id) {
        case "network":
            return networkKind === "ethernet" ? "lan" : Network.wifiIconName;
        case "vpn":
            return "vpn_lock";
        case "bluetooth":
            return Bluetooth.connecting ? "bluetooth_searching" : (Bluetooth.connected ? "bluetooth_connected" : "bluetooth");
        case "audio":
            // The device in use while it plays; muted or at zero, the crossed-out speaker.
            return Audio.muted || Audio.volume === 0 ? Audio.iconName : Outputs.materialIcon(outputKind);
        case "microphone":
            return Audio.micMuted ? "mic_off" : "mic";
        case "brightness":
            return brightnessIconName;
        case "battery":
            return Q.batteryIcon(Power.level, Power.charging, Power.batteryAvailable);
        case "idleInhibitor":
            return "local_cafe";
        case "doNotDisturb":
            return "do_not_disturb_on";
        }
        return "";
    }

    function percentText(id) {
        if (id === "audio" && conf.showAudioPercent && Audio.sink?.audio)
            return Units.percent(Audio.volume * 100);
        if (id === "microphone" && conf.showMicPercent && Audio.source?.audio)
            return Units.percent(Audio.micVolume * 100);
        if (id === "battery" && conf.showBatteryPercent)
            return Units.percent(Power.level);
        if (id === "brightness" && conf.showBrightnessPercent && brightnessPercent >= 0)
            return Units.percent(brightnessPercent);
        if (id === "bluetooth" && conf.showBluetoothBatteryPercent && Bluetooth.lowestBattery >= 0)
            return Units.percent(Bluetooth.lowestBattery * 100);
        return "";
    }

    // ---- audio quick switch ----

    // drift · Sound's quick switch (parts/sound/quickSwitch.js): the outputs and inputs picked
    // there, and the outputs used last (session.json, kept by the bar's BluetoothSwitch.qml).
    property var soundConf: DS.read(DriftSettings.store("driftSound"), SoundD.defaults)
    property var recentOutputs: DriftSession.value("recentOutputs", [])
    // A click on the microphone icon cycles the picked inputs; with none picked it is the pill's.
    readonly property bool inputCycling: QS.picked(soundConf.inputSwitch).length > 0

    function liveNames(nodes) {
        return nodes.map(n => n.name);
    }

    // The next output (and the input picked with it); false when there is no output at all.
    function switchNext() {
        Audio.deviceRevision;
        const step = QS.nextOutput({
            outputs: soundConf.outputSwitch,
            recent: recentOutputs,
            sinks: liveNames(Audio.sinks),
            sources: liveNames(Audio.sources),
            current: Audio.sink?.name ?? ""
        });
        const node = Audio.sinks.find(n => n.name === step.output);
        if (!node)
            return false;
        if (node.name !== Audio.sink?.name)
            Audio.setSink(node);
        const input = Audio.sources.find(n => n.name === step.input);
        if (input && input.name !== Audio.source?.name)
            Audio.setSource(input);
        flash("audio", Audio.displayName(node));
        return true;
    }

    // The next picked input; false when none is picked or connected.
    function switchNextInput() {
        const name = QS.nextInput(soundConf.inputSwitch, liveNames(Audio.sources), Audio.source?.name ?? "");
        const node = Audio.sources.find(n => n.name === name);
        if (!node)
            return false;
        if (node.name !== Audio.source?.name)
            Audio.setSource(node);
        flash("microphone", Audio.displayName(node));
        return true;
    }

    function flash(group, text) {
        flashGroup = group;
        flashText = text;
        flashing = true;
        flashTimer.restart();
    }

    // The new device's name slides out next to the icon for a moment.
    property string flashGroup: "audio"
    property string flashText: ""
    property bool flashing: false
    Timer {
        id: flashTimer
        interval: 2200
        onTriggered: root.flashing = false
    }

    // ---- wheel ----

    property real wheelAcc: 0
    function wheelStep(delta) {
        const r = Q.wheel(delta, wheelAcc);
        wheelAcc = r.acc;
        return r.step;
    }
    function wheelVolume(delta) {
        const step = wheelStep(delta);
        if (!step || !Audio.sink?.audio)
            return;
        const dir = step > 0 ? 1 : -1;
        if (A.atEnd(Math.round(Audio.volume * 100), Audio.sinkMaxPercent, Audio.muted, dir))
            Hyprland.dispatch(`hl.dsp.global("driftosd:volume-${dir > 0 ? "up" : "down"}")`);
        Audio.setVolume(Audio.volume * 100 + step);
        volumeStepped();
    }
    function wheelMic(delta) {
        const step = wheelStep(delta);
        if (!step || !Audio.source?.audio)
            return;
        Audio.setMicVolume(Audio.micVolume * 100 + step);
        micStepped();
    }
    function wheelBrightness(delta) {
        const step = wheelStep(delta);
        if (!step || !brightnessDevice)
            return;
        Brightness.setPercent(brightnessDevice, Math.max(1, Math.min(100, brightnessPercent + step)));
    }

    ServiceRef {
        service: Network
        active: root.conf.showNetworkIcon || root.conf.showVpnIcon
    }
    ServiceRef {
        service: Bluetooth
    }
    ServiceRef {
        service: Audio
    }
    ServiceRef {
        service: Brightness
        active: root.conf.showBrightnessIcon
    }
    ServiceRef {
        service: Power
        active: root.conf.showBatteryIcon
    }
}
