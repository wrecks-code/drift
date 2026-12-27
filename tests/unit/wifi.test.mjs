// Unit tests for joining a new Wi-Fi network (kit/services/network.js): what a row asks by the
// network's key management, the nmcli command an enterprise network's row sends, joining one that
// doesn't show its name, and the saved networks. Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { spawnSync } from "node:child_process";
import { mkdtempSync, writeFileSync, readFileSync as read, chmodSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import vm from "node:vm";

const eq = (a, b) => assert.deepEqual(JSON.parse(JSON.stringify(a)), b);
const ctx = {};
const src = readFileSync(new URL("../../kit/services/network.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "");
vm.runInNewContext(src + "\nthis.N = { joinValues, joinFields, lockLabel, joinReady, serverCheckLine, eapProfileArgs, eapCommand, eapSecretFile, eapFailLine, parseConnections, wifiProfiles, parseSsids, savedNetworks, savedLine, hiddenReady, hiddenProfileArgs, hiddenSecretFile, hiddenCommand, hiddenFailLine, portalName, portalUrl, busString, portalStep, portalMessage, parseDeviceShow, parseInUse, band, wifiDetails, parseShare, wifiQrText, shareFailLine, parseWired, linkSpeed, wiredOn, wiredLine, wiredDetails };", ctx);
const N = ctx.N;

test("wifi: a PSK network's row asks for one password, 8 to 63 characters", () => {
    eq(N.joinFields("psk"), ["password"]);
    assert.equal(N.lockLabel("psk"), "Password");
    assert.equal(N.joinReady("psk", { password: "1234567" }), false);
    assert.equal(N.joinReady("psk", { password: "12345678" }), true);
    assert.equal(N.joinReady("psk", { password: "ab".repeat(32) }), true);
    // A user name never makes a PSK row ready on its own.
    assert.equal(N.joinReady("psk", { identity: "alice", password: "" }), false);
});

test("wifi: an enterprise network's row asks for a user name and a password", () => {
    eq(N.joinFields("eap"), ["identity", "password"]);
    eq(N.joinValues("alice", "pw", "ttls", "file", "/c.pem", "d.example"), { identity: "alice", password: "pw", method: "ttls", ca: "file", caCert: "/c.pem", domain: "d.example" });
    assert.equal(N.lockLabel("eap"), "User name and password");
    assert.equal(N.joinReady("eap", { identity: "alice", password: "" }), false);
    assert.equal(N.joinReady("eap", { identity: " ", password: "pw" }), false);
    assert.equal(N.joinReady("eap", { identity: "alice", password: "pw", ca: "system" }), true);
    // A certificate file needs an absolute path.
    assert.equal(N.joinReady("eap", { identity: "alice", password: "pw", ca: "file", caCert: "uni.pem" }), false);
    assert.equal(N.joinReady("eap", { identity: "alice", password: "pw", ca: "file", caCert: "/etc/ssl/uni.pem" }), true);
    // Open and other networks have no row.
    eq(N.joinFields("open"), []);
    eq(N.joinFields("other"), []);
    assert.equal(N.joinReady("open", { password: "12345678" }), false);
    assert.equal(N.lockLabel("other"), "Secured");
});

test("wifi: the enterprise profile, system CA store by default, no password on the command line", () => {
    eq(N.eapProfileArgs({ ssid: "eduroam", identity: " alice@uni.example ", password: "secret", method: "peap", ca: "system", domain: "" }),
        ["type", "wifi", "con-name", "eduroam", "ssid", "eduroam", "wifi-sec.key-mgmt", "wpa-eap", "802-1x.eap", "peap", "802-1x.phase2-auth", "mschapv2", "802-1x.identity", "alice@uni.example", "802-1x.system-ca-certs", "yes"]);
    const ttls = N.eapProfileArgs({ ssid: "Corp", identity: "bob", method: "ttls", ca: "file", caCert: "/etc/ssl/corp.pem", domain: "radius.corp.example" });
    eq(ttls.slice(8), ["802-1x.eap", "ttls", "802-1x.phase2-auth", "mschapv2", "802-1x.identity", "bob", "802-1x.ca-cert", "/etc/ssl/corp.pem", "802-1x.domain-suffix-match", "radius.corp.example"]);
    // Not checking the server: no CA, no domain, and the row says so.
    const none = N.eapProfileArgs({ ssid: "Lab", identity: "c", method: "peap", ca: "none", domain: "x.example" });
    assert.ok(!none.some(a => /ca-cert|domain/.test(a)), none.join(" "));
    assert.match(N.serverCheckLine("none"), /not checked/);
    assert.equal(N.serverCheckLine("system"), "");
    const cmd = N.eapCommand({ ssid: "eduroam", identity: "alice", password: "secret", method: "peap", ca: "system" });
    assert.ok(!cmd.includes("secret") && !cmd.join(" ").includes("secret"), "password on the command line");
    assert.equal(N.eapSecretFile("se\\cr\net"), "802-1x.password:se\\\\cret\n");
});

// The command run against a fake nmcli: what it adds, what it brings up, the password read from stdin.
test("wifi: joining an enterprise network runs nmcli add, then up with the password from stdin", () => {
    const dir = mkdtempSync(join(tmpdir(), "drift-wifi-"));
    const log = join(dir, "log");
    writeFileSync(join(dir, "nmcli"), `#!/bin/sh
printf '%s\\n' "LC_ALL=$LC_ALL $*" >> "${log}"
case "$1 $2" in
"connection add") echo "Connection '$6' (0f6b1d2e-1c3a-4b5d-9e8f-123456789abc) successfully added." ;;
"connection up") [ "$5" = passwd-file ] && cat "$6" >> "${log}"
    if [ -n "$FAIL" ]; then echo "Error: Connection activation failed: Secrets were required, but not provided." >&2; exit 4; fi ;;
esac
`);
    chmodSync(join(dir, "nmcli"), 0o755);
    const cmd = N.eapCommand({ ssid: "eduroam", identity: "alice@uni.example", method: "ttls", ca: "system", domain: "uni.example" });
    const env = { ...process.env, PATH: dir + ":" + process.env.PATH };
    // Through `cat |`: Quickshell hands stdin over a pipe, node over a socket /dev/stdin can't open.
    const piped = ["-c", 'cat | "$0" "$@"', ...cmd];
    let r = spawnSync("sh", piped, { input: N.eapSecretFile("pa:ss"), env, encoding: "utf8" });
    assert.equal(r.status, 0, r.stderr);
    const lines = read(log, "utf8").trim().split("\n");
    eq(lines, [
        "LC_ALL=C connection add type wifi con-name eduroam ssid eduroam wifi-sec.key-mgmt wpa-eap 802-1x.eap ttls 802-1x.phase2-auth mschapv2 802-1x.identity alice@uni.example 802-1x.system-ca-certs yes 802-1x.domain-suffix-match uni.example",
        "LC_ALL=C connection up uuid 0f6b1d2e-1c3a-4b5d-9e8f-123456789abc passwd-file /dev/stdin",
        "802-1x.password:pa:ss",
    ]);
    r = spawnSync("sh", piped, { input: N.eapSecretFile("wrong"), env: { ...env, FAIL: "1" }, encoding: "utf8" });
    assert.notEqual(r.status, 0);
    assert.equal(N.eapFailLine(r.stderr), "Couldn't sign in. Check the user name, the password and the settings under More.");
    assert.match(N.eapFailLine("Error: failed to modify 802-1x.ca-cert: certificate file not found."), /^Couldn't use the certificate/);
    assert.equal(N.eapFailLine("Error: No Wi-Fi device found."), "Couldn't join: No Wi-Fi device found");
});

test("wifi: saved networks come from NetworkManager's profiles, in reach or not", () => {
    const conns = N.parseConnections("Home:u1:802-11-wireless:wlp0:activated:yes\nOld\\: flat:u2:802-11-wireless:::no\nOffice:u3:802-11-wireless:::yes\nvpn.example:u4:vpn:::yes\n");
    const wifi = N.wifiProfiles(conns);
    eq(wifi.map(p => [p.name, p.autoconnect]), [["Home", true], ["Old: flat", false], ["Office", true]]);
    // The network's name can differ from the profile's.
    const ssids = N.parseSsids("connection.uuid:u1\n802-11-wireless.ssid:Home\n\nconnection.uuid:u3\n802-11-wireless.ssid:CORP\\:5G\n");
    eq(ssids, { u1: "Home", u3: "CORP:5G" });
    const saved = N.savedNetworks(wifi, ssids, ["Home", "CORP:5G", "Neighbour"]);
    eq(saved.map(p => [p.name, p.ssid, p.connected, p.inReach, p.autoJoin]), [
        ["Home", "Home", true, true, true],
        ["Office", "CORP:5G", false, true, true],
        ["Old: flat", "Old: flat", false, false, false],
    ]);
    assert.equal(N.savedLine(saved[0], true), "Connected");
    assert.equal(N.savedLine(saved[1], true), "In reach");
    assert.equal(N.savedLine(saved[2], true), "Not in reach · joins only when you click it");
    // Wi-Fi off: nothing is in reach, so the line doesn't say so.
    assert.equal(N.savedLine(saved[1], false), "");
    assert.equal(N.savedLine(saved[2], false), "Joins only when you click it");
});

test("wifi: joining a network that doesn't show its name", () => {
    assert.equal(N.hiddenReady({ ssid: " ", security: "open" }), false);
    assert.equal(N.hiddenReady({ ssid: "Attic", security: "open" }), true);
    assert.equal(N.hiddenReady({ ssid: "Attic", security: "psk", password: "short" }), false);
    assert.equal(N.hiddenReady({ ssid: "Attic", security: "psk", password: "long enough" }), true);
    assert.equal(N.hiddenReady({ ssid: "Attic", security: "eap", identity: "bob", password: "pw", ca: "system" }), true);
    // 32 bytes at most: 11 three-byte characters are 33.
    assert.equal(N.hiddenReady({ ssid: "€".repeat(10), security: "open" }), true);
    assert.equal(N.hiddenReady({ ssid: "€".repeat(11), security: "open" }), false);
    eq(N.hiddenProfileArgs({ ssid: " Attic ", security: "open" }), ["type", "wifi", "con-name", "Attic", "ssid", "Attic", "802-11-wireless.hidden", "yes"]);
    eq(N.hiddenProfileArgs({ ssid: "Attic", security: "psk", password: "secret12" }).slice(8), ["wifi-sec.key-mgmt", "wpa-psk"]);
    eq(N.hiddenProfileArgs({ ssid: "Corp", security: "eap", identity: "bob", method: "peap", ca: "system" }).slice(6),
        ["802-11-wireless.hidden", "yes", "wifi-sec.key-mgmt", "wpa-eap", "802-1x.eap", "peap", "802-1x.phase2-auth", "mschapv2", "802-1x.identity", "bob", "802-1x.system-ca-certs", "yes"]);
    assert.equal(N.hiddenSecretFile({ security: "psk", password: "a\\b" }), "802-11-wireless-security.psk:a\\\\b\n");
    assert.equal(N.hiddenSecretFile({ security: "eap", password: "pw" }), "802-1x.password:pw\n");
    assert.equal(N.hiddenSecretFile({ security: "open" }), "");
    const cmd = N.hiddenCommand({ ssid: "Attic", security: "psk", password: "secret12" });
    assert.ok(!cmd.join(" ").includes("secret12"), "password on the command line");
    assert.equal(N.hiddenFailLine("psk", "Error: Connection activation failed: The Wi-Fi network could not be found.\n"), "No network with this name is in reach.");
    assert.equal(N.hiddenFailLine("psk", "Error: Connection activation failed: Secrets were required, but not provided.\n"), "Couldn't join. Check the name and the password.");
    assert.equal(N.hiddenFailLine("open", ""), "Couldn't join. Check the name.");
    assert.match(N.hiddenFailLine("eap", "Error: Connection activation failed: 802.1X supplicant took too long to authenticate.\n"), /user name, the password/);
});

// Against a fake nmcli: add, up with the password from stdin; a failure deletes the profile again.
test("wifi: a hidden network's profile goes again when joining it fails", () => {
    const dir = mkdtempSync(join(tmpdir(), "drift-wifi-"));
    const log = join(dir, "log");
    writeFileSync(join(dir, "nmcli"), `#!/bin/sh
printf '%s\\n' "$*" >> "${log}"
case "$*" in
"connection add"*) echo "Connection '$4' (0f6b1d2e-1c3a-4b5d-9e8f-123456789abc) successfully added." ;;
*"connection up"*) case "$*" in *passwd-file*) cat /dev/stdin >> "${log}" ;; esac
    if [ -n "$FAIL" ]; then echo "Error: Connection activation failed: The Wi-Fi network could not be found." >&2; exit 4; fi ;;
esac
`);
    chmodSync(join(dir, "nmcli"), 0o755);
    const env = { ...process.env, PATH: dir + ":" + process.env.PATH };
    const o = { ssid: "Attic", security: "psk", password: "pa:ss word" };
    const piped = ["-c", 'cat | "$0" "$@"', ...N.hiddenCommand(o)];
    let r = spawnSync("sh", piped, { input: N.hiddenSecretFile(o), env, encoding: "utf8" });
    assert.equal(r.status, 0, r.stderr);
    eq(read(log, "utf8").trim().split("\n"), [
        "connection add type wifi con-name Attic ssid Attic 802-11-wireless.hidden yes wifi-sec.key-mgmt wpa-psk",
        "--wait 60 connection up uuid 0f6b1d2e-1c3a-4b5d-9e8f-123456789abc passwd-file /dev/stdin",
        "802-11-wireless-security.psk:pa:ss word",
    ]);
    writeFileSync(log, "");
    r = spawnSync("sh", piped, { input: N.hiddenSecretFile(o), env: { ...env, FAIL: "1" }, encoding: "utf8" });
    assert.equal(r.status, 4);
    assert.equal(N.hiddenFailLine("psk", r.stderr), "No network with this name is in reach.");
    assert.equal(read(log, "utf8").trim().split("\n").pop(), "connection delete uuid 0f6b1d2e-1c3a-4b5d-9e8f-123456789abc");
    // An open one: no passwd-file.
    writeFileSync(log, "");
    r = spawnSync("sh", ["-c", 'cat | "$0" "$@"', ...N.hiddenCommand({ ssid: "Cafe", security: "open" })], { input: "", env, encoding: "utf8" });
    assert.equal(r.status, 0, r.stderr);
    assert.equal(read(log, "utf8").trim().split("\n")[1], "--wait 60 connection up uuid 0f6b1d2e-1c3a-4b5d-9e8f-123456789abc");
});

test("wifi: a captive portal's sign-in, once per network while it lasts", () => {
    assert.equal(N.portalName("WIFIonICE"), "WIFIonICE");
    assert.equal(N.portalName(""), "the network");
    // NetworkManager's check address when it is plain http, else a plain http one.
    assert.equal(N.busString('s "http://connectivity-check.ubuntu.com/"\n'), "http://connectivity-check.ubuntu.com/");
    assert.equal(N.busString('s ""'), "");
    assert.equal(N.portalUrl("http://connectivity-check.ubuntu.com/"), "http://connectivity-check.ubuntu.com/");
    assert.equal(N.portalUrl("https://check.example/"), "http://example.com/");
    assert.equal(N.portalUrl(""), "http://example.com/");
    let r = N.portalStep({ notified: "" }, false, "Hotel");
    assert.equal(r.send, false);
    r = N.portalStep(r.state, true, "Hotel");
    assert.equal(r.send, true);
    r = N.portalStep(r.state, true, "Hotel");
    assert.equal(r.send, false);
    r = N.portalStep(r.state, true, "Train");
    assert.equal(r.send, true);
    r = N.portalStep(r.state, false, "Train");
    eq(r.state, { notified: "" });
    assert.equal(N.portalStep(r.state, true, "Train").send, true);
    assert.equal(N.portalMessage("Hotel").summary, "Sign in to Hotel");
});

test("wifi details: addresses, gateway and DNS from nmcli device show", () => {
    const ip = N.parseDeviceShow([
        "IP4.ADDRESS[1]:192.0.2.23/24",
        "IP4.GATEWAY:192.0.2.1",
        "IP4.DNS[1]:192.0.2.3",
        "IP4.DNS[2]:1.1.1.1",
        "IP6.ADDRESS[1]:2001:db8::5/64",
        "IP6.ADDRESS[2]:fe80::1234/64",
        "IP6.GATEWAY:fe80::1",
        "IP6.DNS[1]:--",
        ""].join("\n"));
    eq(ip, { ip4: ["192.0.2.23"], gateway4: "192.0.2.1", dns4: ["192.0.2.3", "1.1.1.1"], ip6: ["2001:db8::5"], gateway6: "fe80::1", dns6: [] });
    eq(N.parseDeviceShow(""), { ip4: [], gateway4: "", dns4: [], ip6: [], gateway6: "", dns6: [] });
});

test("wifi details: band, channel and speed of the access point in use", () => {
    const ap = N.parseInUse(" :2412 MHz:1:54 Mbit/s\n*:5180 MHz:36:270 Mbit/s\n");
    eq(ap, { freq: 5180, channel: 36, rate: "270 Mbit/s" });
    assert.equal(N.parseInUse(" :2412 MHz:1:54 Mbit/s\n"), null);
    assert.equal(N.band(2437), "2.4 GHz");
    assert.equal(N.band(5500), "5 GHz");
    assert.equal(N.band(6115), "6 GHz");
    assert.equal(N.band(0), "");
    const rows = N.wifiDetails({ signal: 56, ap, ip: N.parseDeviceShow("IP4.ADDRESS[1]:10.0.0.2/8\nIP4.DNS[1]:10.0.0.1\nIP6.DNS[1]:2001:db8::53"), security: "WPA2 Personal" });
    eq(rows, [
        { label: "Signal", value: "56%" },
        { label: "Band", value: "5 GHz · channel 36" },
        { label: "Speed", value: "270 Mbit/s" },
        { label: "Security", value: "WPA2 Personal" },
        { label: "IP address", value: "10.0.0.2" },
        { label: "DNS", value: "10.0.0.1, 2001:db8::53" }]);
    // Nothing known yet: only what is.
    eq(N.wifiDetails({ signal: 0, ap: null, ip: null, security: "" }), []);
});

test("wifi share: the QR code's text for a WPA personal, open and hidden network", () => {
    const share = N.parseShare("802-11-wireless.ssid:Café; \"Home\"\n802-11-wireless.hidden:no\n802-11-wireless-security.key-mgmt:wpa-psk\n802-11-wireless-security.psk:pa:ss;w,ord\\\n");
    eq(share, { ssid: "Café; \"Home\"", hidden: false, keyMgmt: "wpa-psk", password: "pa:ss;w,ord\\" });
    assert.equal(N.wifiQrText(share), "WIFI:T:WPA;S:Café\\; \\\"Home\\\";P:pa\\:ss\\;w\\,ord\\\\;;");
    assert.equal(N.shareFailLine(share, 0), "");
    const sae = N.parseShare("802-11-wireless.ssid:Attic\n802-11-wireless.hidden:yes\n802-11-wireless-security.key-mgmt:sae\n802-11-wireless-security.psk:attic-password\n");
    assert.equal(N.wifiQrText(sae), "WIFI:T:WPA;S:Attic;P:attic-password;H:true;;");
    const open = N.parseShare("802-11-wireless.ssid:Guest\n802-11-wireless.hidden:no\n802-11-wireless-security.key-mgmt:\n802-11-wireless-security.psk:\n");
    assert.equal(N.wifiQrText(open), "WIFI:T:nopass;S:Guest;;");
});

test("wifi share: what can't be shared says why", () => {
    const eap = N.parseShare("802-11-wireless.ssid:eduroam\n802-11-wireless-security.key-mgmt:wpa-eap\n");
    assert.equal(N.wifiQrText(eap), "");
    assert.equal(N.shareFailLine(eap, 0), "Enterprise networks can't be shared");
    // The password is kept by an agent (keyring), not by NetworkManager.
    const agent = N.parseShare("802-11-wireless.ssid:Home\n802-11-wireless-security.key-mgmt:wpa-psk\n802-11-wireless-security.psk:\n");
    assert.equal(N.wifiQrText(agent), "");
    assert.equal(N.shareFailLine(agent, 0), "The password isn't stored on this computer");
    const wep = N.parseShare("802-11-wireless.ssid:Old\n802-11-wireless-security.key-mgmt:none\n");
    assert.equal(N.shareFailLine(wep, 0), "This network can't be shared");
    assert.equal(N.shareFailLine(N.parseShare(""), 10), "Couldn't read the password");
});

test("wired: nmcli's device blocks give the wired devices with state, speed and addresses", () => {
    const text = [
        "GENERAL.DEVICE:wlp1s0f0", "GENERAL.TYPE:wifi", "GENERAL.STATE:100 (connected)", "GENERAL.CONNECTION:Home", "CAPABILITIES.SPEED:54 Mb/s", "IP4.ADDRESS[1]:192.0.2.65/24", "",
        "GENERAL.DEVICE:enp3s0", "GENERAL.TYPE:ethernet", "GENERAL.STATE:100 (connected)", "GENERAL.CONNECTION:Wired connection 1", "CAPABILITIES.SPEED:1000 Mb/s",
        "IP4.ADDRESS[1]:192.0.2.20/24", "IP4.GATEWAY:192.0.2.1", "IP4.DNS[1]:192.0.2.1", "IP6.ADDRESS[1]:2001:db8::5/64", "IP6.ADDRESS[2]:fe80::1/64", "IP6.GATEWAY:", "",
        "GENERAL.DEVICE:enx001122334455", "GENERAL.TYPE:ethernet", "GENERAL.STATE:20 (unavailable)", "GENERAL.CONNECTION:", "CAPABILITIES.SPEED:unknown", ""
    ].join("\n");
    const w = N.parseWired(text);
    eq(w.map(d => [d.device, d.state, d.connection, d.speed]), [["enp3s0", 100, "Wired connection 1", 1000], ["enx001122334455", 20, "", 0]]);
    eq(w[0].ip.ip4, ["192.0.2.20"]);
    eq(w[0].ip.ip6, ["2001:db8::5"]);
    eq(N.parseWired(""), []);
});

test("wired: a device's line and switch say connected, no cable, off or connecting", () => {
    assert.equal(N.wiredLine({ state: 100, speed: 1000 }), "Connected · 1 Gbit/s");
    assert.equal(N.wiredLine({ state: 100, speed: 2500 }), "Connected · 2.5 Gbit/s");
    assert.equal(N.wiredLine({ state: 100, speed: 100 }), "Connected · 100 Mbit/s");
    assert.equal(N.wiredLine({ state: 100, speed: 0 }), "Connected");
    assert.equal(N.wiredLine({ state: 20 }), "No cable");
    assert.equal(N.wiredLine({ state: 30 }), "Off");
    assert.equal(N.wiredLine({ state: 70 }), "Connecting…");
    assert.equal(N.wiredOn({ state: 70 }), true);
    assert.equal(N.wiredOn({ state: 30 }), false);
    assert.equal(N.wiredOn({ state: 20 }), false);
    assert.equal(N.linkSpeed(0), "");
});

test("wired: the connected device's detail rows, named by device when there are two", () => {
    const one = { device: "enp3s0", state: 100, connection: "Office", speed: 1000, ip: { ip4: ["10.0.0.5"], gateway4: "10.0.0.1", dns4: ["10.0.0.1"], ip6: [], dns6: [] } };
    eq(N.wiredDetails([one]).map(r => r.label), ["Connection", "Speed", "IP address", "Gateway", "DNS"]);
    eq(N.wiredDetails([one])[2], { label: "IP address", value: "10.0.0.5" });
    // Nothing for a device without a cable; the label names the device beside a second one.
    eq(N.wiredDetails([{ device: "enx1", state: 20, ip: {} }]), []);
    eq(N.wiredDetails([one, { device: "enx1", state: 20, ip: {} }])[0].label, "Connection (enp3s0)");
});
