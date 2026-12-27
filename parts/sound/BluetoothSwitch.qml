import QtQuick
import Quickshell
import "../../kit/qs"
import "../../kit/services"
import "../../kit/qs/settings.js" as DS
import "defaults.js" as D
import "bluetoothSwitch.js" as B
import "quickSwitch.js" as QS

// drift · Sound's "Switch to Bluetooth headphones when they connect", run by the Drift bar (once,
// not per monitor; the bar is always there, Settings and Quick Settings are not): a headset
// that connects becomes the output (and, in calls mode, the input), and what played before comes
// back when it is gone. The rules and why WirePlumber does not do it: bluetoothSwitch.js.
// It also keeps the outputs used last (session.json recentOutputs, newest first): with nothing
// picked for the quick switch, the volume icon toggles between the two newest (quickSwitch.js).
Scope {
    id: root

    readonly property var conf: DS.read(DriftSettings.store("driftSound"), D.defaults)

    readonly property ServiceRef audioRef: ServiceRef {
        service: Audio
    }

    property var outputs: B.initial()
    property var inputs: B.initial()

    readonly property bool live: Audio.active && Audio.ready
    // Anything the rules look at; a change runs them once things settle.
    readonly property var watched: [live, Audio.deviceRevision, Audio.sink, Audio.source, Audio.configuredSink, Audio.configuredSource, conf.switchToBluetooth]
    onWatchedChanged: settle.restart()

    // Whoever chose it (a click, Sound, the headset coming), the output in use goes in front.
    readonly property string sinkName: live ? (Audio.sink?.name ?? "") : ""
    onSinkNameChanged: remember.restart()
    Timer {
        id: remember
        interval: 1000
        onTriggered: {
            const recent = DriftSession.value("recentOutputs", []);
            if (root.sinkName === "" || !DriftSession.writable || recent[0] === root.sinkName)
                return;
            DriftSession.set("recentOutputs", QS.remember(recent, root.sinkName));
        }
    }

    function byName(name) {
        return Audio.nodes.find(n => n.name === name && !n.isStream) ?? null;
    }

    function run() {
        if (!live)
            return;
        const now = Date.now();
        const o = B.step(outputs, {
            enabled: conf.switchToBluetooth,
            devices: B.devices(Audio.nodes, true),
            configured: Audio.configuredSink?.name ?? "",
            current: Audio.sink?.name ?? "",
            now: now
        });
        const i = B.step(inputs, {
            enabled: conf.switchToBluetooth,
            devices: B.devices(Audio.nodes, false),
            configured: Audio.configuredSource?.name ?? "",
            current: Audio.source?.name ?? "",
            now: now
        });
        outputs = o.state;
        inputs = i.state;
        if (o.set)
            Audio.setSink(byName(o.set));
        if (i.set)
            Audio.setSource(byName(i.set));
        if (B.waiting(outputs) || B.waiting(inputs))
            grace.restart();
    }

    // Nodes, defaults and profiles change in bursts: one step after they settle.
    Timer {
        id: settle
        interval: 250
        onTriggered: root.run()
    }
    Timer {
        id: grace
        interval: B.GRACE_MS + 100
        onTriggered: root.run()
    }
}
