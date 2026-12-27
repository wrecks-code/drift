// Unit tests for parts/sound/quickSwitch.js: the output a click on the volume icon goes to, the
// microphone that comes along, the microphone icon's own cycle and the list the Sound page
// shows. Names only; nothing touches a real device. Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const ctx = {};
vm.runInNewContext(readFileSync(new URL("../../parts/sound/quickSwitch.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "") + "\nthis.S = { picked, ring, after, pairedInput, nextOutput, nextInput, remember, rows, save };", ctx);
const S = ctx.S;
const plain = v => JSON.parse(JSON.stringify(v));

const ARIA = "alsa_output.usb-Acme_Aria.analog-stereo";
const BT1000 = "bluez_output.AA_BB.1";
const LAPTOP = "alsa_output.pci-0000_00_1f.3.analog-stereo";
const HDMI = "alsa_output.pci-0000_00_1f.3.hdmi-stereo";
const ARIA_MIC = "alsa_input.usb-Acme_Aria.mono-chat";
const LAPTOP_MIC = "alsa_input.pci-0000_00_1f.3.analog-stereo";
const picks = [
    { name: ARIA, label: "Aria", input: ARIA_MIC },
    { name: BT1000, label: "BT-1000X", input: LAPTOP_MIC }
];
const sinks = [LAPTOP, ARIA, HDMI, BT1000];
const sources = [LAPTOP_MIC, ARIA_MIC];

test("two picked: a click toggles between them, the paired microphone follows", () => {
    assert.deepEqual(plain(S.nextOutput({ outputs: picks, recent: [], sinks, sources, current: ARIA })), { output: BT1000, input: LAPTOP_MIC });
    assert.deepEqual(plain(S.nextOutput({ outputs: picks, recent: [], sinks, sources, current: BT1000 })), { output: ARIA, input: ARIA_MIC });
});

test("playing on an output that is not picked: the first picked one", () => {
    assert.equal(S.nextOutput({ outputs: picks, recent: [], sinks, sources, current: HDMI }).output, ARIA);
});

test("a picked output that is not connected is skipped; one left means that one", () => {
    const three = [{ name: HDMI, label: "TV" }].concat(picks);
    assert.equal(S.nextOutput({ outputs: three, recent: [], sinks: [LAPTOP, ARIA, BT1000], sources, current: BT1000 }).output, ARIA);
    assert.equal(S.nextOutput({ outputs: picks, recent: [], sinks: [LAPTOP, ARIA], sources, current: LAPTOP }).output, ARIA);
});

test("nothing picked: the two outputs used last are the pair", () => {
    const recent = [BT1000, ARIA, LAPTOP];
    assert.equal(S.nextOutput({ outputs: [], recent, sinks, sources, current: BT1000 }).output, ARIA);
    assert.equal(S.nextOutput({ outputs: [], recent, sinks, sources, current: ARIA }).output, BT1000);
    assert.deepEqual(plain(S.ring([], recent, sinks)), [BT1000, ARIA]);
});

test("nothing picked, one used before that is gone now: the next used one, then the other connected ones", () => {
    assert.deepEqual(plain(S.ring([], [BT1000, ARIA, LAPTOP], [LAPTOP, ARIA, HDMI])), [ARIA, LAPTOP]);
    assert.deepEqual(plain(S.ring([], [ARIA], sinks)), [ARIA, LAPTOP]);
    assert.deepEqual(plain(S.ring([], [], sinks)), [LAPTOP, ARIA]);
});

test("picked but none connected: the recent pair, not nothing", () => {
    assert.equal(S.nextOutput({ outputs: [{ name: "gone", label: "Gone" }], recent: [BT1000, ARIA], sinks, sources, current: BT1000 }).output, ARIA);
});

test("no output at all: nothing to switch to", () => {
    assert.deepEqual(plain(S.nextOutput({ outputs: picks, recent: [BT1000], sinks: [], sources, current: "" })), { output: "", input: "" });
});

test("nothing picked: the input stays as it is", () => {
    assert.equal(S.nextOutput({ outputs: [], recent: [BT1000, ARIA], sinks, sources, current: BT1000 }).input, "");
});

test("pairing: none, or an input that is not connected, leaves the input alone", () => {
    assert.equal(S.pairedInput([{ name: ARIA, label: "Aria", input: "" }], ARIA, sources), "");
    assert.equal(S.pairedInput([{ name: ARIA, label: "Aria" }], ARIA, sources), "");
    assert.equal(S.pairedInput(picks, ARIA, [LAPTOP_MIC]), "");
    assert.equal(S.pairedInput(picks, ARIA, sources), ARIA_MIC);
});

test("microphone icon: cycles the picked inputs that are connected; none picked is none", () => {
    const mics = [{ name: LAPTOP_MIC, label: "Laptop" }, { name: ARIA_MIC, label: "Aria" }];
    assert.equal(S.nextInput(mics, sources, LAPTOP_MIC), ARIA_MIC);
    assert.equal(S.nextInput(mics, sources, ARIA_MIC), LAPTOP_MIC);
    assert.equal(S.nextInput(mics, [LAPTOP_MIC], LAPTOP_MIC), LAPTOP_MIC);
    assert.equal(S.nextInput([], sources, LAPTOP_MIC), "");
});

test("recent outputs: newest first, each once, at most eight", () => {
    assert.deepEqual(plain(S.remember([ARIA, BT1000], BT1000)), [BT1000, ARIA]);
    assert.deepEqual(plain(S.remember(null, ARIA)), [ARIA]);
    assert.deepEqual(plain(S.remember(["a", "b"], "")), ["a", "b"]);
    assert.equal(S.remember("abcdefghij".split(""), "z").length, 8);
});

test("saved list: the JSON text of before, garbage and nameless entries are none", () => {
    assert.deepEqual(plain(S.picked('[{"name":"a","label":"A"},{"label":"no name"}]')), [{ name: "a", label: "A" }]);
    assert.deepEqual(plain(S.picked("{")), []);
    assert.deepEqual(plain(S.picked({ name: "a" })), []);
});

test("page rows: picked first in their order with their input, then the other connected ones off; saved back as picked", () => {
    const live = [{ name: LAPTOP, label: "Speakers" }, { name: BT1000, label: "BT-1000X" }];
    const r = plain(S.rows(picks, live));
    assert.deepEqual(r.map(x => [x.name, x.on, x.connected, x.input]), [[ARIA, true, false, ARIA_MIC], [BT1000, true, true, LAPTOP_MIC], [LAPTOP, false, true, ""]]);
    assert.equal(r[0].label, "Aria");
    r[2].on = true;
    assert.deepEqual(plain(S.save(r, true)).map(x => x.name), [ARIA, BT1000, LAPTOP]);
    assert.deepEqual(plain(S.save(r, false))[0], { name: ARIA, label: "Aria" });
});
