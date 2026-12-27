// Unit tests for kit/services/headset.js: a Bluetooth headset's music and calls modes from
// pw-dump, and the wpctl command that switches them. Fixture: fixtures/pw-dump-cards.json
// (its "_about" says what is recorded). Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const ctx = {};
vm.runInNewContext(readFileSync(new URL("../../kit/services/headset.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "") + "\nthis.H = { cards, cardFor, anyBluetooth, switchCommand, codecOf, formFactors, unknownDevice };", ctx);
const H = ctx.H;
const plain = v => JSON.parse(JSON.stringify(v));
const fixture = JSON.parse(readFileSync(new URL("fixtures/pw-dump-cards.json", import.meta.url), "utf8"));
const dumpText = JSON.stringify(fixture.dump);

test("headset with A2DP and HFP: Music = best A2DP codec, Calls = best headset profile", () => {
    const list = plain(H.cards(dumpText));
    assert.equal(list.length, 1);
    const c = list[0];
    assert.equal(c.id, 201);
    assert.equal(c.description, "BT-1000X");
    assert.equal(c.address, "AA:BB:CC:00:00:01");
    assert.deepEqual(c.music, { index: 2, name: "a2dp-sink", codec: "SBC-XQ" });
    assert.deepEqual(c.calls, { index: 4, name: "headset-head-unit", codec: "mSBC" });
    assert.equal(c.active, "music");
    assert.equal(c.activeCodec, "SBC-XQ");
});

test("a speaker with only A2DP and a USB headset get no row", () => {
    const names = plain(H.cards(dumpText)).map(c => c.description);
    assert.ok(!names.includes("Speaker"));
    assert.ok(!names.includes("Aria Pro Wireless"));
    assert.deepEqual(plain(H.cards([fixture.dump[0]])), []);
    assert.deepEqual(plain(H.cards([fixture.dump[2]])), []);
});

test("the active mode follows the card's Profile; an unusable codec is skipped", () => {
    const hs = JSON.parse(JSON.stringify(fixture.dump[1]));
    hs.info.params.Profile = [hs.info.params.EnumProfile.find(p => p.name === "headset-head-unit-cvsd")];
    hs.info.params.EnumProfile.find(p => p.name === "headset-head-unit").available = "no";
    const c = plain(H.cards([hs]))[0];
    assert.equal(c.active, "calls");
    assert.deepEqual(c.calls, { index: 3, name: "headset-head-unit-cvsd", codec: "CVSD" });
});

test("LE Audio: bap-sink is music, bap-duplex is calls", () => {
    const dev = { id: 9, type: "PipeWire:Interface:Device", info: { props: { "device.api": "bluez5" }, params: {
        EnumProfile: [{ index: 0, name: "off", priority: 0 }, { index: 1, name: "bap-sink", description: "High Fidelity Playback (BAP Sink, codec LC3)", priority: 512 }, { index: 2, name: "bap-duplex", description: "High Fidelity Duplex (BAP Source/Sink, codec LC3)", priority: 512 }],
        Profile: [{ index: 2, name: "bap-duplex" }] } } };
    const c = plain(H.cards([dev]))[0];
    assert.equal(c.music.index, 1);
    assert.equal(c.calls.index, 2);
    assert.equal(c.active, "calls");
});

test("garbage from pw-dump gives no cards", () => {
    assert.deepEqual(plain(H.cards("")), []);
    assert.deepEqual(plain(H.cards("not json")), []);
    assert.deepEqual(plain(H.cards("{}")), []);
});

test("the output in use finds its card by device.id, else by the address in its name", () => {
    const list = H.cards(dumpText);
    assert.equal(H.cardFor(list, { name: "bluez_output.AA_BB_CC_00_00_01.1", properties: { "device.id": 201 } }).id, 201);
    assert.equal(H.cardFor(list, { name: "bluez_output.AA_BB_CC_00_00_01.1", properties: {} }).id, 201);
    assert.equal(H.cardFor(list, { name: "alsa_output.usb-Acme_Aria_Pro_Wireless-00.stereo-game", properties: { "device.id": 66 } }), null);
    assert.equal(H.cardFor(list, null), null);
    assert.equal(H.anyBluetooth([{ name: "alsa_output.x", properties: { "device.api": "alsa" } }]), false);
    assert.equal(H.anyBluetooth([{ name: "bluez_output.AA_BB_CC_00_00_01.1", properties: {} }]), true);
});

test("the switch is wpctl set-profile <device id> <profile index>", () => {
    const c = H.cards(dumpText)[0];
    assert.deepEqual(plain(H.switchCommand(c, "calls")), ["wpctl", "set-profile", "201", "4"]);
    assert.deepEqual(plain(H.switchCommand(c, "music")), ["wpctl", "set-profile", "201", "2"]);
    assert.equal(H.switchCommand(c, "pro-audio"), null);
    assert.equal(H.switchCommand(null, "music"), null);
});

test("formFactors: device id -> form factor, '' when a device has none", () => {
    const dump = [
        { id: 52, type: "PipeWire:Interface:Device", info: { props: { "device.form-factor": "headset" } } },
        { id: 53, type: "PipeWire:Interface:Device", info: { props: {} } },
        { id: 65, type: "PipeWire:Interface:Node", info: { props: { "device.id": 52 } } }
    ];
    assert.deepEqual(JSON.parse(JSON.stringify(H.formFactors(JSON.stringify(dump)))), { 52: "headset", 53: "" });
    assert.deepEqual(JSON.parse(JSON.stringify(H.formFactors("not json"))), {});
});

test("unknownDevice: only a node of a device not read yet", () => {
    const n = id => ({ properties: { "device.id": id } });
    assert.equal(H.unknownDevice([n(52), n(53)], { 52: "headset", 53: "" }), false);
    assert.equal(H.unknownDevice([n(52), n(54)], { 52: "headset" }), true);
    assert.equal(H.unknownDevice([{ properties: {} }], {}), false);
});
