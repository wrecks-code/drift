// Unit tests for parts/sound/bluetoothSwitch.js: Bluetooth headphones that connect become the
// default and the device before comes back when they are gone. Fake nodes named as PipeWire
// names them on a laptop. Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const ctx = {};
vm.runInNewContext(readFileSync(new URL("../../parts/sound/bluetoothSwitch.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "") + "\nthis.B = { address, devices, initial, step, waiting, GRACE_MS };", ctx);
const B = ctx.B;

const USB = "alsa_output.usb-Acme_Aria_Pro_Wireless-00.stereo-game";
const SPEAKER = "alsa_output.pci-0000_00_1f.3-platform-skl_hda_dsp_generic.HiFi__Speaker__sink";
const BT = "bluez_output.AA_BB_CC_00_00_01.1";
const BT_CALLS = "bluez_output.AA_BB_CC_00_00_01.0";
const MIC_USB = "alsa_input.usb-Acme_Aria_Pro_Wireless-00.mono-chat";
const MIC_BT = "bluez_input.AA_BB_CC_00_00_01.0";

// Real devices have an `audio` interface in Quickshell; untyped nodes (media class "…/Internal",
// Midi/Bridge) have none and isSink false.
const sink = name => ({ name, isSink: true, isStream: false, audio: {} });
const source = name => ({ name, isSink: false, isStream: false, audio: {} });
const untyped = (name, properties = {}) => ({ name, isSink: false, isStream: false, audio: null, properties });

// A tiny world: what PipeWire has and what is configured / in use; `tick` steps the rules and
// applies what they set, as BluetoothSwitch.qml does.
function world({ sinks, configured, enabled = true }) {
    const w = { nodes: sinks.map(sink), configured, current: configured, enabled, now: 0, state: B.initial(), sets: [] };
    w.tick = (ms = 300) => {
        w.now += ms;
        const r = B.step(w.state, { enabled: w.enabled, devices: B.devices(w.nodes, true), configured: w.configured, current: w.current, now: w.now });
        w.state = r.state;
        if (r.set) {
            w.sets.push(r.set);
            w.configured = w.current = r.set;
        }
        return r.set;
    };
    w.add = name => { w.nodes.push(sink(name)); };
    // WirePlumber falls back to some other device; Quickshell shows the configured node as gone.
    w.remove = (name, fallback = SPEAKER) => {
        w.nodes = w.nodes.filter(n => n.name !== name);
        if (w.current === name)
            w.current = fallback;
        if (w.configured === name)
            w.configured = "";
    };
    return w;
}

test("addresses from both name forms and from properties", () => {
    assert.equal(B.address({ name: "bluez_output.AA:BB:CC:00:00:01" }), "AA:BB:CC:00:00:01");
    assert.equal(B.address({ name: BT }), "AA:BB:CC:00:00:01");
    assert.equal(B.address({ name: MIC_BT }), "AA:BB:CC:00:00:01");
    assert.equal(B.address({ name: "x", properties: { "device.api": "bluez5", "api.bluez5.address": "aa:bb:cc:00:00:03" } }), "AA:BB:CC:00:00:03");
    assert.equal(B.address({ name: USB }), "");
    assert.deepEqual(JSON.parse(JSON.stringify(B.devices([sink(USB), source(MIC_BT), { name: "app", isSink: true, isStream: true }], true))), [{ name: USB, bt: "" }]);
});

test("connect switches and remembers, disconnect goes back", () => {
    const w = world({ sinks: [USB, SPEAKER], configured: USB });
    assert.equal(w.tick(), "");
    w.add(BT);
    assert.equal(w.tick(), BT);
    assert.equal(w.state.active.back, USB);
    assert.equal(w.tick(), "");
    w.remove(BT);
    assert.equal(w.tick(), "", "waits in case the headset only changes mode");
    assert.equal(B.waiting(w.state), true);
    assert.equal(w.tick(B.GRACE_MS), USB);
    assert.equal(w.current, USB);
    assert.equal(w.state.active, null);
});

test("a mode switch (music to calls) keeps the headset and what to go back to", () => {
    const w = world({ sinks: [USB], configured: USB });
    w.tick();
    w.add(BT);
    w.tick();
    w.tick();
    w.remove(BT, USB);
    w.tick(500);
    w.add(BT_CALLS);
    assert.equal(w.tick(500), BT_CALLS);
    assert.equal(w.state.active.back, USB);
    w.remove(BT_CALLS);
    w.tick();
    assert.equal(w.tick(B.GRACE_MS), USB);
});

test("a manual choice in between is kept", () => {
    const w = world({ sinks: [USB, SPEAKER], configured: USB });
    w.tick();
    w.add(BT);
    w.tick();
    w.tick();
    w.configured = w.current = SPEAKER;
    w.tick();
    assert.equal(w.state.active, null);
    w.remove(BT);
    w.tick();
    assert.equal(w.tick(B.GRACE_MS), "");
    assert.equal(w.current, SPEAKER);
    assert.deepEqual([...w.sets], [BT]);
});

test("before WirePlumber confirms the switch, the old configured device is no manual choice", () => {
    const w = world({ sinks: [USB], configured: USB });
    w.tick();
    w.add(BT);
    const r = B.step(w.state, { enabled: true, devices: B.devices(w.nodes, true), configured: USB, current: USB, now: 1000 });
    assert.equal(r.set, BT);
    const r2 = B.step(r.state, { enabled: true, devices: B.devices(w.nodes, true), configured: USB, current: USB, now: 1300 });
    assert.notEqual(r2.state.active, null);
});

test("the setting off does nothing", () => {
    const w = world({ sinks: [USB], configured: USB, enabled: false });
    w.tick();
    w.add(BT);
    assert.equal(w.tick(), "");
    w.remove(BT, USB);
    w.tick();
    assert.equal(w.tick(B.GRACE_MS), "");
    assert.deepEqual([...w.sets], []);
});

test("turned on with the headset there: nothing until it connects again", () => {
    const w = world({ sinks: [USB, BT], configured: USB, enabled: false });
    w.tick();
    w.tick();
    w.enabled = true;
    assert.equal(w.tick(), "");
});

test("start with the headset already there does nothing", () => {
    const w = world({ sinks: [USB, BT], configured: USB });
    assert.equal(w.tick(), "");
    assert.equal(w.tick(), "");
    w.remove(BT, USB);
    w.tick();
    assert.equal(w.tick(B.GRACE_MS), "");
    assert.deepEqual([...w.sets], []);
    // It connects again later: now it switches.
    w.add(BT);
    assert.equal(w.tick(), BT);
});

test("WirePlumber switched by itself (the headset was the configured one): back to what played", () => {
    const w = world({ sinks: [USB, SPEAKER], configured: "" });
    w.current = USB;
    w.tick();
    w.add(BT);
    w.configured = w.current = BT;
    assert.equal(w.tick(), BT);
    assert.equal(w.state.active.back, USB);
    w.remove(BT);
    w.tick();
    assert.equal(w.tick(B.GRACE_MS), USB);
});

test("the device to go back to is gone too: nothing", () => {
    const w = world({ sinks: [USB, SPEAKER], configured: USB });
    w.tick();
    w.add(BT);
    w.tick();
    w.nodes = w.nodes.filter(n => n.name !== USB);
    w.remove(BT);
    w.tick();
    assert.equal(w.tick(B.GRACE_MS), "");
});

test("microphone: only a calls-mode headset has an input, and it follows", () => {
    let st = B.initial();
    const step = (nodes, configured, now) => {
        const r = B.step(st, { enabled: true, devices: B.devices(nodes, false), configured, current: configured, now });
        st = r.state;
        return r.set;
    };
    assert.equal(step([source(MIC_USB), sink(BT)], MIC_USB, 0), "");
    assert.equal(step([source(MIC_USB), sink(BT)], MIC_USB, 300), "", "music mode: no microphone node, nothing");
    assert.equal(step([source(MIC_USB), source(MIC_BT)], MIC_USB, 600), MIC_BT);
    assert.equal(step([source(MIC_USB), source(MIC_BT)], MIC_BT, 900), "");
    assert.equal(step([source(MIC_USB)], "", 1200), "");
    assert.equal(step([source(MIC_USB)], "", 1200 + B.GRACE_MS), MIC_USB);
});

// The nodes as `pw-dump` shows them on a laptop (WirePlumber 0.5.13 with
// bluetooth.autoswitch-to-headset-profile) for the BT-1000X. Both kinds stepped as
// BluetoothSwitch.qml does; setSource refuses a node that is no source, as Quickshell does.
const ADDR = "AA:BB:CC:00:00:01";
const LOOP_SINK = "bluez_output." + ADDR;
const LOOP_MIC = "bluez_input." + ADDR;
const btProps = profile => ({ "device.api": "bluez5", "api.bluez5.address": ADDR, "api.bluez5.profile": profile });
const MUSIC = [
    sink(LOOP_SINK),
    source(LOOP_MIC),
    untyped("bluez_output_internal.AA_BB_CC_00_00_01.1", btProps("a2dp-sink")),
    untyped("bluez_playback_internal." + ADDR),
    untyped("bluez_capture_internal." + ADDR),
    untyped("bluez_midi.server", { "device.api": "bluez5" })
];
const CALLS = [
    sink(LOOP_SINK),
    source(LOOP_MIC),
    untyped("bluez_output_internal.AA_BB_CC_00_00_01.1", btProps("headset-head-unit")),
    untyped("bluez_input_internal.AA_BB_CC_00_00_01.0", btProps("headset-head-unit")),
    untyped("bluez_playback_internal." + ADDR),
    untyped("bluez_capture_internal." + ADDR),
    untyped("bluez_midi.server", { "device.api": "bluez5" })
];
const SPEAKER_MIC = "alsa_input.pci-0000_00_1f.3-platform-skl_hda_dsp_generic.HiFi__Mic1__source";

function bar(base) {
    const b = { base, extra: [], sink: USB, source: MIC_USB, cSink: USB, cSource: MIC_USB, now: 0, out: B.initial(), inp: B.initial(), errors: [], sets: [] };
    const nodes = () => b.base.concat(b.extra);
    const byName = name => nodes().find(n => n.name === name && !n.isStream) || null;
    b.tick = (ms = 300) => {
        b.now += ms;
        const o = B.step(b.out, { enabled: true, devices: B.devices(nodes(), true), configured: b.cSink, current: b.sink, now: b.now });
        const i = B.step(b.inp, { enabled: true, devices: B.devices(nodes(), false), configured: b.cSource, current: b.source, now: b.now });
        b.out = o.state;
        b.inp = i.state;
        if (o.set) {
            b.sets.push("sink " + o.set);
            b.sink = b.cSink = o.set;
        }
        if (i.set) {
            const n = byName(i.set);
            if (!n || n.isSink || !n.audio)
                b.errors.push("Cannot change default source to a node that is not a source: " + i.set);
            else {
                b.sets.push("source " + i.set);
                b.source = b.cSource = i.set;
            }
        }
    };
    b.connect = list => { b.extra = list; };
    // WirePlumber falls back to some device; the configured one reads as "" while it is gone.
    b.disconnect = () => {
        b.extra = [];
        if (b.sink.startsWith("bluez_"))
            b.sink = SPEAKER;
        if (b.source.startsWith("bluez_"))
            b.source = SPEAKER_MIC;
        if (b.cSink.startsWith("bluez_"))
            b.cSink = "";
        if (b.cSource.startsWith("bluez_"))
            b.cSource = "";
    };
    return b;
}

test("untyped Bluetooth nodes are no devices, the autoswitch microphone only in calls mode", () => {
    const names = list => [...B.devices(list, false)].map(d => d.name);
    assert.deepEqual([...B.devices(MUSIC, true)].map(d => d.name), [LOOP_SINK]);
    assert.deepEqual(names(MUSIC), []);
    assert.deepEqual(names(CALLS), [LOOP_MIC]);
    assert.equal(B.address({ name: "bluez_input_internal.AA_BB_CC_00_00_01.0" }), ADDR);
});

test("a headset in music mode switches the output, leaves the microphone, logs nothing", () => {
    const b = bar([sink(USB), sink(SPEAKER), source(MIC_USB), source(SPEAKER_MIC)]);
    b.tick();
    b.connect(MUSIC);
    b.tick();
    b.tick();
    assert.deepEqual(b.errors, []);
    assert.deepEqual(b.sets, ["sink " + LOOP_SINK]);
    assert.equal(b.source, MIC_USB);
    b.disconnect();
    b.tick();
    b.tick(B.GRACE_MS);
    assert.deepEqual(b.errors, []);
    assert.equal(b.sink, USB);
    assert.equal(b.source, MIC_USB, "the microphone was never touched");
    assert.deepEqual(b.sets, ["sink " + LOOP_SINK, "sink " + USB]);
});

test("a headset in calls mode switches output and microphone, both go back", () => {
    const b = bar([sink(USB), sink(SPEAKER), source(MIC_USB), source(SPEAKER_MIC)]);
    b.tick();
    b.connect(CALLS);
    b.tick();
    b.tick();
    assert.deepEqual(b.errors, []);
    assert.equal(b.sink, LOOP_SINK);
    assert.equal(b.source, LOOP_MIC);
    b.disconnect();
    b.tick();
    b.tick(B.GRACE_MS);
    assert.deepEqual(b.errors, []);
    assert.equal(b.sink, USB);
    assert.equal(b.source, MIC_USB);
});

test("music, then calls, then music: the microphone follows and goes back", () => {
    const b = bar([sink(USB), source(MIC_USB)]);
    b.tick();
    b.connect(MUSIC);
    b.tick();
    b.connect(CALLS);
    b.tick();
    assert.equal(b.source, LOOP_MIC);
    b.connect(MUSIC);
    b.tick();
    b.tick(B.GRACE_MS);
    assert.equal(b.source, MIC_USB);
    assert.equal(b.sink, LOOP_SINK, "the output stays on the headset");
    assert.deepEqual(b.errors, []);
});
