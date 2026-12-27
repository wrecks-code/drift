import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

// The action at critical battery (kit/services/power.js, parts/power `batteryCriticalAction`).
const src = readFileSync(new URL("../../kit/services/power.js", import.meta.url), "utf8").replace(/^\.pragma library$/m, "").replace(/^\.import .*$/gm, "");
const P = new Function(src + "; return { stillCritical, criticalCommand, alertMessage, alertStep, CRITICAL_GRACE_MS };")();
const CONF = { low: 20, critical: 10 };
const on = (level, extra) => Object.assign({ available: true, level: level, charging: false, pluggedIn: false }, extra || {});

test("the action runs only while the battery is still critical", () => {
    assert.equal(P.stillCritical(on(8), CONF), true);
    assert.equal(P.stillCritical(on(8, { pluggedIn: true }), CONF), false, "plugged in during the minute");
    assert.equal(P.stillCritical(on(8, { charging: true }), CONF), false);
    assert.equal(P.stillCritical(on(12), CONF), false);
    assert.equal(P.stillCritical(on(0), CONF), false, "0: no reading");
    assert.equal(P.stillCritical({ available: false }, CONF), false, "no battery");
    assert.equal(P.stillCritical(on(15), { low: 15, critical: 30 }), true, "critical never above low");
});

test("suspend or hibernate, nothing else", () => {
    assert.deepEqual(P.criticalCommand("suspend"), ["systemctl", "suspend"]);
    assert.deepEqual(P.criticalCommand("hibernate"), ["systemctl", "hibernate"]);
    assert.deepEqual(P.criticalCommand("off"), []);
    assert.deepEqual(P.criticalCommand("poweroff"), []);
    assert.equal(P.CRITICAL_GRACE_MS, 60000);
});

test("the critical warning says what follows", () => {
    assert.match(P.alertMessage("critical", 9, "suspend").body, /suspends in a minute/);
    assert.match(P.alertMessage("critical", 9, "hibernate").body, /hibernates in a minute/);
    assert.equal(P.alertMessage("critical", 9, "off").body, "9% left. Plug in now.");
    assert.equal(P.alertMessage("low", 19, "suspend").body, "19% left.");
});
