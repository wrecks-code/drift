.pragma library

// "Switch to Bluetooth headphones when they connect" (drift · Sound), on plain objects so it is
// testable. One state per kind (outputs, inputs), stepped whenever the devices or the defaults
// change; BluetoothSwitch.qml (in the Drift bar) does the switching.
//
// Why Drift has to do it: WirePlumber (0.5, default-nodes/) ranks the configured default
// (`default.configured.audio.sink`, what a choice in Drift or pavucontrol writes) 30000 above any
// device's own priority while it is there, so a headset that connects later never wins. Only
// when the configured device is gone does it fall back to the newest one of its stack that is
// there, which need not be the one used before the headset.
//
// - A Bluetooth device that appears while the session runs becomes the default; what played
//   before is remembered (`back`). Devices there at the first step are left alone.
// - When the headset is gone for GRACE_MS (a switch between music and calls makes new nodes in
//   between), the remembered device becomes the default again, if it is there.
// - A device the user picks meanwhile (any other than the headset) wins: nothing goes back.
// - Inputs: the microphone follows only while the headset is in calls mode.
//
// Which nodes count: only real audio devices, i.e. nodes Quickshell gives an `audio`
// interface. WirePlumber's Bluetooth nodes with an "…/Internal" media class
// (`bluez_output_internal.…`, `bluez_input_internal.…`, the loopback streams) are untyped in
// Quickshell (isSink false, isStream false) but carry the headset's address; counted as inputs,
// a music-mode headset's internal sink became "the new microphone", and Quickshell refused it with
// "Cannot change default source to a node that is not a source". And with WirePlumber's
// autoswitch (bluetooth.autoswitch-to-headset-profile) the headset's microphone
// `bluez_input.<AA:BB:…>` is a loopback that is there in music mode too (recording from it
// switches the headset to calls mode), so it counts only while the headset's own calls-mode input
// (`bluez_input_internal.…`) is there.

var GRACE_MS = 3000;

// The Bluetooth address of a node ("AA:BB:CC:00:00:01"), "" when it is not a Bluetooth one.
// Names: "bluez_output.AA:BB:CC:00:00:01", "bluez_output.AA_BB_CC_00_00_01.1", "bluez_input.…".
function address(node) {
    if (!node)
        return "";
    const p = node.properties || {};
    const m = /^bluez_(?:output|input)(?:_internal)?\.([0-9A-Fa-f]{2}(?:[:_][0-9A-Fa-f]{2}){5})/.exec(node.name || "");
    if (m)
        return m[1].replace(/_/g, ":").toUpperCase();
    if (p["device.api"] === "bluez5" && p["api.bluez5.address"])
        return String(p["api.bluez5.address"]).toUpperCase();
    return "";
}

// WirePlumber's autoswitch microphone: "bluez_input.<AA:BB:CC:DD:EE:FF>" (address with colons).
function loopbackInput(node) {
    const p = (node && node.properties) || {};
    return p["bluez5.loopback"] === true || p["bluez5.loopback"] === "true" || /^bluez_input\.[0-9A-Fa-f]{2}(?::[0-9A-Fa-f]{2}){5}$/.test((node && node.name) || "");
}

// The step's devices from Pipewire nodes: real outputs (`sinks`) or inputs, { name, bt }.
function devices(nodes, sinks) {
    const all = nodes || [];
    const calls = {};
    for (const n of all)
        if (n && /^bluez_input_internal\./.test(n.name || ""))
            calls[address(n)] = true;
    const out = [];
    for (const n of all) {
        if (!n || !n.name || n.isStream || !n.audio || !!n.isSink !== !!sinks)
            continue;
        const bt = address(n);
        if (!sinks && bt && loopbackInput(n) && !calls[bt])
            continue;
        out.push({ name: n.name, bt: bt });
    }
    return out;
}

function initial() {
    return { started: false, seen: [], active: null, lastDefault: "" };
}

// input: { enabled, devices: [{ name, bt }], configured: the name the user (or Drift) chose, ""
// when unknown or gone; current: the name in use; now: ms }.
// Returns { state, set: a device name to make the default, or "" }.
function step(state, input) {
    const s = JSON.parse(JSON.stringify(state || initial()));
    const list = input.devices || [];
    const bt = list.filter(d => d.bt);
    const btOf = name => {
        const d = list.find(x => x.name === name);
        return d ? d.bt : address({ name: name });
    };
    const current = input.current || "";
    let set = "";

    if (!s.started) {
        s.started = true;
        s.seen = bt.map(d => d.name);
        s.lastDefault = current;
        return { state: s, set: "" };
    }

    const fresh = bt.filter(d => s.seen.indexOf(d.name) === -1);
    s.seen = bt.map(d => d.name);

    if (!input.enabled) {
        s.active = null;
        s.lastDefault = current || s.lastDefault;
        return { state: s, set: "" };
    }

    // The user picked another device: keep it, go back to nothing.
    if (s.active && input.configured) {
        if (btOf(input.configured) === s.active.address)
            s.active.confirmed = true;
        else if (s.active.confirmed)
            s.active = null;
    }

    for (const d of fresh) {
        if (s.active && s.active.address === d.bt) {
            s.active.gone = 0;
        } else {
            const before = s.active ? s.active.back : (btOf(s.lastDefault) === d.bt ? "" : s.lastDefault);
            s.active = { address: d.bt, back: before, confirmed: input.configured === d.name, gone: 0 };
        }
        set = d.name;
    }

    if (s.active && !bt.some(d => d.bt === s.active.address)) {
        if (!s.active.gone)
            s.active.gone = input.now;
        if (input.now - s.active.gone >= GRACE_MS) {
            const back = s.active.back;
            if (back && list.some(d => d.name === back) && back !== input.configured)
                set = back;
            s.active = null;
        }
    } else if (s.active) {
        s.active.gone = 0;
    }

    if (current)
        s.lastDefault = current;
    return { state: s, set: set };
}

// Whether the state waits for the headset to stay gone (run step again after GRACE_MS).
function waiting(state) {
    return !!(state && state.active && state.active.gone);
}
