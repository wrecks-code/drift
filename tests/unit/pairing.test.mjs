// Unit tests for parts/bluetooth/pairing.js `wrong`: the pairing prompt says a pairing did
// not work when the device it said yes to asks again soon after. Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const ctx = {};
vm.runInNewContext(readFileSync(new URL("../../parts/bluetooth/pairing.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "") + "\nthis.P = { wrong, RETRY_MS };", ctx);
const P = ctx.P;

const KEYBOARD = "/org/bluez/hci0/dev_00_11_22_33_44_01";
const ask = { id: 2, kind: "pin", device: KEYBOARD, name: "Keyboard K380" };

test("the same device asking again soon after a yes did not pair", () => {
    const line = P.wrong(ask, { device: KEYBOARD, at: 1000 }, 31000);
    assert.equal(line, "Keyboard K380 did not pair. Check the code and try again.");
});

test("no wrong answer for a first ask, another device or an old yes", () => {
    assert.equal(P.wrong(ask, null, 1000), "");
    assert.equal(P.wrong(ask, { device: "/org/bluez/hci0/dev_00_11_22_33_44_03", at: 1000 }, 2000), "");
    assert.equal(P.wrong(ask, { device: KEYBOARD, at: 1000 }, 1000 + P.RETRY_MS + 1), "");
    assert.equal(P.wrong(null, { device: KEYBOARD, at: 1000 }, 2000), "");
});

test("a device without a name", () => {
    assert.match(P.wrong({ ...ask, name: "" }, { device: KEYBOARD, at: 0 }, 10), /^The device did not pair/);
});
