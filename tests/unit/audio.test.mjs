// Unit tests for kit/services/outputs.js and quick.js: which icon an output gets,
// the group order, the wheel, Material names. The cases are
// real PipeWire properties (a desktop PC). Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const ctx = {};
vm.runInNewContext(readFileSync(new URL("../../kit/services/outputs.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "") + "\nthis.A = { kind, materialIcon };", ctx);
const { kind, materialIcon } = ctx.A;
const dsctx = {};
vm.runInNewContext(readFileSync(new URL("../../kit/qs/settings.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "") + "\nthis.DS = { list };", dsctx);
const qctx = { DS: dsctx.DS };
vm.runInNewContext(readFileSync(new URL("../../parts/quickSettings/quick.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "").replace(/^\.import .*$/gm, "") + "\nthis.Q = { order, sections, tiles, shown, SECTIONS, TILES, wheel, brightnessKind, brightnessLevel, batteryIcon };", qctx);
const Q = qctx.Q;
const plain = v => JSON.parse(JSON.stringify(v));
const node = (name, props = {}) => ({ name, properties: props });

test("USB gaming headset (Aria, game and chat) = headset", () => {
    for (const p of ["stereo-game", "mono-chat"])
        assert.equal(kind(node(`alsa_output.usb-Acme_Aria_Pro_Wireless-00.${p}`, { "device.bus": "usb", "device.form-factor": "headset" })), "headset");
});

test("the form factor sits on the node's device (pw-dump): Aria node = headset, laptop speaker = speaker", () => {
    const forms = { 52: "headset", 53: "" };
    const aria = node("alsa_output.usb-Acme_Aria_Pro_Wireless-00.stereo-game", { "device.id": 52, "device.icon-name": "audio-card-analog" });
    const laptop = node("alsa_output.pci-0000_00_1f.3-platform-sof_sdw.HiFi__Speaker__sink", { "device.id": 53, "device.icon-name": "audio-card-analog" });
    assert.equal(kind(aria, forms), "headset");
    assert.equal(kind(laptop, forms), "speaker");
    assert.equal(kind(aria, {}), "speaker");
    assert.equal(kind(aria), "speaker");
});

test("Bluetooth output = headphones, even though it calls itself a headset (HFP)", () => {
    assert.equal(kind(node("bluez_output.AA_BB_CC_00_00_01.1", { "api.bluez5.profile": "a2dp-sink" })), "headphones");
    assert.equal(kind(node("bluez_output.AA_BB_CC_00_00_01.1", { "device.form-factor": "headset" })), "headphones");
});

test("HDMI / DisplayPort = display, analog = speaker", () => {
    assert.equal(kind(node("alsa_output.pci-0000_01_00.1.hdmi-stereo-extra2", { "device.profile.description": "Digital Stereo (HDMI 3)" })), "display");
    assert.equal(kind(node("alsa_output.pci-0000_16_00.6.analog-stereo", { "device.profile.description": "Analog Stereo" })), "speaker");
});

test("a saved name alone (device not connected) still gets its kind where the name tells", () => {
    assert.equal(kind({ name: "bluez_output.AA_BB_CC_00_00_01.1" }), "headphones");
    assert.equal(kind({ name: "alsa_output.pci-0000_01_00.1.hdmi-stereo" }), "display");
    assert.equal(kind(null), "speaker");
});

test("every kind has a Material icon for menus", () => {
    for (const k of ["headset", "headphones", "display", "speaker"])
        assert.ok(materialIcon(k) && materialIcon(k) !== "", k);
});

test("quick settings: saved order first, unknown ids dropped, the rest in default order", () => {
    const o = plain(Q.order("vpn, nonsense,audio"));
    assert.deepEqual(plain(Q.order(["vpn", "nonsense", "audio"])).slice(0, 2), ["vpn", "audio"]);
    assert.deepEqual(o.slice(0, 3), ["vpn", "audio", "network"]);
    assert.equal(o.length, 9);
    assert.deepEqual(plain(Q.order("")).slice(0, 2), ["network", "vpn"]);
});

test("quick settings popout: sections and tiles keep today's layout until reordered", () => {
    assert.deepEqual(plain(Q.sections("")), ["user", "sliders", "powerProfile", "tiles", "drives", "devices"]);
    assert.deepEqual(plain(Q.tiles("")).slice(0, 6), ["wifi", "bluetooth", "vpn", "nightLight", "doNotDisturb", "keepAwake"]);
    assert.deepEqual(plain(Q.sections("tiles, gone,user")), ["tiles", "user", "sliders", "powerProfile", "drives", "devices"]);
    assert.equal(Q.tiles("lock,wifi").length, Q.TILES.length);
    assert.deepEqual(plain(Q.tiles("lock,wifi")).slice(0, 3), ["lock", "wifi", "bluetooth"]);
});

test("quick settings popout: shown unless its setting says no, new tiles off by default", () => {
    const dctx = {};
    vm.runInNewContext(readFileSync(new URL("../../parts/quickSettings/defaults.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "") + "\nthis.D = defaults;", dctx);
    const D = dctx.D;
    for (const t of Q.TILES)
        assert.equal(typeof D[t.key], "boolean", t.key);
    for (const s of Q.SECTIONS)
        assert.equal(D[s.key], true, s.key);
    const before = ["wifi", "bluetooth", "vpn", "nightLight", "doNotDisturb", "keepAwake"];
    assert.deepEqual(plain(Q.TILES.filter(t => Q.shown(D, Q.TILES, t.id)).map(t => t.id)), before);
    assert.equal(Q.shown({ showTiles: false }, Q.SECTIONS, "tiles"), false);
    assert.equal(Q.shown({}, Q.SECTIONS, "drives"), true);
    assert.equal(Q.shown(D, Q.TILES, "nonsense"), false);
});

test("quick settings: mouse notches step 5, touchpad deltas add up to 1", () => {
    assert.deepEqual(plain(Q.wheel(120, 0)), { step: 5, acc: 0 });
    assert.deepEqual(plain(Q.wheel(-240, 0)), { step: -5, acc: 0 });
    let r = Q.wheel(40, 0);
    assert.equal(r.step, 0);
    r = Q.wheel(70, r.acc);
    assert.deepEqual(plain(r), { step: 1, acc: 0 });
});

test("quick settings: brightness glyphs and battery icons", () => {
    assert.equal(Q.brightnessKind("keyboard"), "keyboard");
    assert.equal(Q.brightnessKind("brightness_low"), "sun");
    assert.equal(Q.brightnessLevel("brightness_high"), 3);
    assert.equal(Q.batteryIcon(96, false, true), "battery_full");
    assert.equal(Q.batteryIcon(50, false, true), "battery_3_bar");
    assert.equal(Q.batteryIcon(5, false, true), "battery_alert");
    assert.equal(Q.batteryIcon(85, true, true), "battery_charging_90");
    assert.equal(Q.batteryIcon(10, true, true), "battery_charging_20");
    assert.equal(Q.batteryIcon(50, false, false), "battery_std");
});
