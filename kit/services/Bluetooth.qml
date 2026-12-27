pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Bluetooth as QB
import "../qs"

// The default adapter and its devices. States are plain strings ("connected", "connecting", …)
// so widgets don't need Quickshell.Bluetooth (whose `Bluetooth` would clash with this name).
// Searching and pairing (setSearching, pair) are the same for Quick Settings and Settings.
// Module "pairing" (`ServiceRef { service: Bluetooth; modules: ["pairing"] }`, the Drift bar only):
// drift-bt-agent registers as BlueZ's pairing agent; what it asks for is `pairAsk`, the prompt
// answers with answerPair() or cancelPair().
RefCounted {
    id: root

    moduleRefs: ({ pairing: 0 })
    readonly property bool agentWanted: active && moduleRefs.pairing > 0
    // Registered with BlueZ as the default pairing agent.
    readonly property bool agentReady: agent.ready
    // Other pairing agents that run (blueman-applet): pairing is left to them.
    property var otherAgents: []
    // What BlueZ waits for, oldest first ({ id, kind, device, name, address, icon, code, entered, service }).
    readonly property var pairAsks: agent.asks
    readonly property var pairAsk: agent.ask

    // answer: { ok: true } (yes), { ok: true, pin } / { ok: true, passkey }, { ok: false } (no).
    function answerPair(id, answer) {
        agent.answer(id, answer);
    }
    function cancelPair(id) {
        agent.cancel(id);
    }

    readonly property var adapter: active ? QB.Bluetooth.defaultAdapter : null
    readonly property bool available: adapter !== null
    readonly property var devices: adapter ? adapter.devices.values : []
    readonly property var connectedDevices: devices.filter(d => d.connected)
    readonly property var pairedDevices: devices.filter(d => d.paired || d.bonded)
    // Devices a search found; ones without a name show only their address and are left out.
    readonly property var foundDevices: devices.filter(d => !d.paired && !d.bonded && d.name !== "" && d.name.replace(/-/g, ":") !== d.address)
    readonly property bool connected: connectedDevices.length > 0
    readonly property bool connecting: devices.some(d => d.state === QB.BluetoothDeviceState.Connecting)
    readonly property string adapterState: adapter ? stateName(adapter.state) : "absent"

    // The MT7922 adapter needs ~20 s at boot; Quickshell keeps the snapshot from when it appeared
    // (Powered=false, Enabling) and can miss the Powered=true right after. While stuck there, ask
    // BlueZ once; any real state change moves the adapter out of Enabling and clears this.
    property bool poweredOnBus: false
    readonly property bool stuckEnabling: available && !adapter.enabled && adapter.state === QB.BluetoothAdapterState.Enabling
    readonly property bool enabled: available && (adapter.enabled || poweredOnBus)

    // Lowest battery (0..1) of the connected devices that report one, -1 = none.
    readonly property real lowestBattery: {
        let lowest = -1;
        for (const d of connectedDevices)
            if (d.batteryAvailable && (lowest < 0 || d.battery < lowest))
                lowest = d.battery;
        return lowest;
    }

    function stateName(s) {
        switch (s) {
        case QB.BluetoothAdapterState.Enabled:
            return "enabled";
        case QB.BluetoothAdapterState.Enabling:
            return "enabling";
        case QB.BluetoothAdapterState.Disabling:
            return "disabling";
        case QB.BluetoothAdapterState.Blocked:
            return "blocked";
        }
        return "disabled";
    }
    function deviceState(d) {
        switch (d?.state) {
        case QB.BluetoothDeviceState.Connected:
            return "connected";
        case QB.BluetoothDeviceState.Connecting:
            return "connecting";
        case QB.BluetoothDeviceState.Disconnecting:
            return "disconnecting";
        }
        return "disconnected";
    }

    // The Material icon for a device's kind.
    function iconName(d) {
        const i = String(d?.icon || "");
        return i.includes("headset") || i.includes("headphone") ? "headphones" : i.includes("mouse") ? "mouse" : i.includes("keyboard") ? "keyboard" : i.includes("phone") ? "smartphone" : i.includes("gaming") || i.includes("joystick") ? "sports_esports" : i.includes("audio") ? "speaker" : "bluetooth";
    }
    // "Connected · battery 80%", "Not connected", …
    function statusText(d) {
        const s = deviceState(d);
        const battery = d.batteryAvailable ? " · battery " + Math.round(d.battery * 100) + "%" : "";
        return (s === "connected" ? "Connected" : s === "connecting" ? "Connecting…" : s === "disconnecting" ? "Disconnecting…" : "Not connected") + battery;
    }

    function setEnabled(on) {
        if (adapter)
            adapter.enabled = on;
    }

    // Visible to other devices (BlueZ's Discoverable: a phone finds this computer and can pair
    // from its side); BlueZ switches it off again after the adapter's timeout (3 min by default).
    readonly property bool discoverable: adapter?.discoverable ?? false
    function setDiscoverable(on) {
        const a = on ? adapter : QB.Bluetooth.defaultAdapter;
        if (a && a.discoverable !== on)
            a.discoverable = on;
    }
    // A paired device's name on this computer (BlueZ's Alias; empty: the device's own name again).
    function rename(d, name) {
        if (d)
            d.name = String(name ?? "").trim();
    }
    // Trusted: it connects without asking (BlueZ's Trusted), the way it reconnects by itself.
    function setTrusted(d, on) {
        if (d && d.trusted !== on)
            d.trusted = on;
    }
    // "80%" while a device reports its battery, "" otherwise.
    function batteryText(d) {
        return d?.batteryAvailable ? Math.round(d.battery * 100) + "%" : "";
    }

    // Searching for new devices (BlueZ's discovery); whoever starts it stops it when it closes.
    // Stopping (and hiding, setDiscoverable(false)) reaches the adapter even after the last
    // reference went: a page that closes lets go of the service before its own last words.
    readonly property bool searching: adapter?.discovering ?? false
    function setSearching(on) {
        const a = on ? adapter : QB.Bluetooth.defaultAdapter;
        if (a && a.discovering !== on)
            a.discovering = on;
    }
    // Pair a found device, trust it, and connect it once pairing went through. A code or a yes
    // the device needs comes up in the Drift bar's prompt.
    property var connectAfterPairing: []
    function pair(d) {
        if (!d || d.paired || d.pairing)
            return;
        connectAfterPairing = connectAfterPairing.concat([String(d.address)]);
        d.trusted = true;
        d.pair();
    }
    Instantiator {
        model: root.connectAfterPairing.length > 0 ? root.devices : []
        delegate: Connections {
            required property var modelData
            target: modelData
            function onPairedChanged() {
                const a = String(modelData.address);
                if (modelData.paired && root.connectAfterPairing.includes(a)) {
                    root.connectAfterPairing = root.connectAfterPairing.filter(x => x !== a);
                    modelData.connect();
                }
            }
        }
    }

    onStuckEnablingChanged: {
        poweredOnBus = false;
        if (stuckEnabling)
            poweredCheck.restart();
    }
    Timer {
        id: poweredCheck
        interval: 3000
        onTriggered: if (root.stuckEnabling)
            busRead.running = true
    }
    AgentProcess {
        id: agent
        wanted: root.agentWanted
        // An absolute path, as the units and the session find Drift's tools.
        command: [Paths.tool("drift-bt-agent")]
        onMessage: m => {
            if (m.other) {
                root.otherAgents = m.other;
                console.warn("drift-bt-agent: " + m.other.join(", ") + " is the pairing agent, Drift leaves pairing to it");
            } else if (m.update) {
                agent.asks = agent.asks.map(a => a.id === m.update.id ? Object.assign({}, a, {
                        entered: m.update.entered
                    }) : a);
            } else if (m.error) {
                console.warn("drift-bt-agent: " + m.error);
            }
        }
    }

    Process {
        id: busRead
        command: ["busctl", "--system", "get-property", "org.bluez", root.adapter?.dbusPath ?? "/", "org.bluez.Adapter1", "Powered"]
        stdout: StdioCollector {
            onStreamFinished: root.poweredOnBus = root.stuckEnabling && text.trim() === "b true"
        }
    }
}
