// Unit tests for the logic behind kit/services (the .js next to each service). Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import { loadClock, loadDates, loadDuration, deDE } from "./clock-lib.mjs";

// Values come from another realm (vm): compare their JSON.
const eq = (a, b) => assert.deepEqual(JSON.parse(JSON.stringify(a)), b);

function load(file, names) {
    const ctx = { Clock: loadClock(), Dates: loadDates(), Dur: loadDuration() };
    const src = readFileSync(new URL("../../kit/services/" + file, import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "").replace(/^\.import .*$/gm, "");
    vm.runInNewContext(src + "\nthis.X = { " + names.join(", ") + " };", ctx);
    return ctx.X;
}

const S = load("sysload.js", ["cpuTimes", "cpuUsage", "memory", "nvidia", "cpuHwmon", "cpuZone", "cpuSensor", "milliToC", "degrees"]);
const fixture = name => readFileSync(new URL("fixtures/" + name, import.meta.url), "utf8");
const T = load("traffic.js", ["totals", "rates", "hogsLine"]);
const Pc = load("procs.js", ["statLine", "parse", "withCpu", "clean", "group", "byApp", "execIndex", "execEntry", "nameIndex", "namedEntry", "fullName", "pmon"]);
const N = load("network.js", ["splitTerse", "parseConnections", "activeVpns", "vpnStatus", "vpnFailLine", "kind", "percent", "wifiBars", "wifiIconName", "secretFields", "secretValid", "secretTitle", "secretLine"]);
const A = load("audio.js", ["devices", "displayName", "level", "iconName", "clampPercent", "atEnd", "apps", "appVolume", "appMuted", "systemSounds", "systemSoundsCommand", "playCommand"]);
const P = load("power.js", ["summary", "alertStep", "alertMessage", "chargeLimitFrom", "chargeLimitText", "batteryLine", "profilesFrom", "appName", "holdLine"]);
const B = load("brightness.js", ["parseBrightnessctl", "parseDdcDetect", "parseVcp", "percent", "rawFor", "defaultDevice", "iconName"]);
const Med = load("media.js", ["pick"]);
const Pr = load("privacy.js", ["classify", "cameraProcesses", "castEvent", "monitorGone", "castMonitors"]);
const No = load("notifications.js", ["matches", "policy", "showPopup", "prune", "timeoutMs", "imageUrl", "imageIconName", "appIconUrl", "progress", "stackTag", "sameAs", "actions", "buttons", "overFullscreen", "age", "nextMorning", "stored", "describe", "socketPath", "shared", "reorder"]);
const W = load("weather.js", ["parseCoords", "wmoFromSymbol", "isDayAt", "sunTimes", "fromOpenMeteo"]);

test("sysload: CPU load between two /proc/stat samples, guest time not counted twice", () => {
    const a = S.cpuTimes("cpu  100 0 100 800 0 0 0 0 50 0\ncpu0 1 2 3 4");
    const b = S.cpuTimes("cpu  200 0 200 1400 0 0 0 0 90 0\n");
    eq(a, { idle: 800, total: 1000 });
    assert.equal(S.cpuUsage(a, b), 25);
    assert.equal(S.cpuUsage(null, b), null);
    assert.equal(S.cpuUsage(b, a), null);
});

test("sysload: memory used = total - available; garbage = null", () => {
    const m = S.memory("MemTotal:       32768000 kB\nMemFree: 1 kB\nMemAvailable:   16384000 kB\n");
    eq(m, { totalMB: 32000, usedMB: 16000, percent: 50 });
    assert.equal(S.memory("nothing"), null);
});

test("sysload: nvidia-smi line, [N/A] fields are null; hwmon chip and millidegrees", () => {
    eq(S.nvidia("37, 2048, 16376, 54"), { load: 37, vramUsedMB: 2048, vramTotalMB: 16376, temp: 54, pciId: "", name: "" });
    eq(S.nvidia("[N/A], 2048, 16376, 54, 0x278610DE, NVIDIA GeForce RTX 4070"), { load: null, vramUsedMB: 2048, vramTotalMB: 16376, temp: 54, pciId: "10de:2786", name: "NVIDIA GeForce RTX 4070" });
    assert.equal(S.nvidia("No devices were found"), null);
    assert.equal(S.cpuHwmon("/sys/class/hwmon/hwmon0 nvme\n/sys/class/hwmon/hwmon3 k10temp\n"), "/sys/class/hwmon/hwmon3");
    assert.equal(S.cpuHwmon("/sys/class/hwmon/hwmon0 nvme"), "");
    assert.equal(S.milliToC("54875\n"), 55);
    assert.equal(S.milliToC(""), null);
    assert.equal(S.milliToC("0\n"), null);
});

test("sysload: the CPU sensor from the sensor listing, a hwmon chip before a thermal zone, none = \"\"", () => {
    assert.equal(S.cpuSensor(fixture("sensors-laptop-intel.txt")), "/sys/class/hwmon/hwmon5/temp1_input");
    assert.equal(S.cpuSensor(fixture("sensors-zone-only.txt")), "/sys/class/thermal/thermal_zone2/temp");
    assert.equal(S.cpuSensor(fixture("sensors-none.txt")), "");
    assert.equal(S.cpuSensor(""), "");
});

test("sysload: a temperature as the bar shows it, in °C or °F, nothing without one", () => {
    assert.equal(S.degrees(54.6, false), "55°");
    assert.equal(S.degrees(55, true), "131°");
    assert.equal(S.degrees(0, false), "0°");
    assert.equal(S.degrees(NaN, false), "");
    assert.equal(S.degrees(null, true), "");
    assert.equal(S.degrees(undefined, false), "");
});

test("traffic: physical interfaces only, Mbit/s, a counter reset gives null", () => {
    const dev = "Inter-| Receive\n lo: 999 0 0 0 0 0 0 0 999 0\n enp5s0: 1000000 5 0 0 0 0 0 0 500000 3\n wg0-mullvad: 77 0 0 0 0 0 0 0 77 0\n wlp6s0: 0 0 0 0 0 0 0 0 0 0\n";
    const t = T.totals(dev);
    eq(t, { rx: 1000000, tx: 500000 });
    const r = T.rates({ t: 0, rx: 0, tx: 0 }, { t: 1000, rx: 1250000, tx: 125000 });
    eq(r, { down: 10, up: 1 });
    assert.equal(T.rates({ t: 0, rx: 10, tx: 0 }, { t: 1000, rx: 5, tx: 0 }), null);
});

test("traffic: nethogs lines, blocks, noise", () => {
    assert.equal(T.hogsLine("Refreshing:"), "refresh");
    eq(T.hogsLine("/usr/lib/firefox/firefox/4242/1000\t12.5\t3400.25"), { pid: 4242, name: "/usr/lib/firefox/firefox", up: 12.5, down: 3400.25 });
    assert.equal(T.hogsLine("Adding local address: 192.168.1.2"), null);
    assert.equal(T.hogsLine("unknown TCP/0/0\t0\t0").pid, 0);
});

test("procs: stat lines with odd names, CPU share between reads, memory", () => {
    const line = (pid, name, ppid, ut, st, rss) => `${pid} (${name}) S ${ppid} 1 1 0 -1 0 0 0 0 0 ${ut} ${st} 0 0 20 0 1 0 100 1000 ${rss} 0`;
    eq(Pc.statLine(line(7, "Web Content (x)", 3, 10, 5, 256)), { pid: 7, ppid: 3, name: "Web Content (x)", ticks: 15, memKB: 1024 });
    assert.equal(Pc.statLine("garbage"), null);
    const a = Pc.parse(["cpu  100 0 100 800 0 0 0 0 0 0", line(1, "systemd", 0, 0, 0, 10), line(7, "firefox", 1, 50, 0, 100)].join("\n"));
    const b = Pc.parse(["cpu  200 0 100 900 0 0 0 0 0 0", line(1, "systemd", 0, 0, 0, 10), line(7, "firefox", 1, 100, 0, 100), line(9, "new", 1, 30, 0, 1)].join("\n"));
    assert.equal(a.total, 1000);
    eq(Pc.withCpu(null, a).map(p => p.cpu), [0, 0]);
    eq(Pc.withCpu(a, b).map(p => [p.pid, p.cpu]), [[1, 0], [7, 25], [9, 0]]);
});

test("procs: programs grouped by clean name, top by score, biggest process named", () => {
    assert.equal(Pc.clean("/usr/bin/foo --x"), "foo");
    assert.equal(Pc.clean("C:\\Games\\Bar.exe"), "Bar");
    const g = Pc.group([{ pid: 1, name: "/usr/bin/a", cpu: 1 }, { pid: 2, name: "a", cpu: 5 }, { pid: 3, name: "b", cpu: 4 }, { pid: 4, name: "", cpu: 9 }], ["cpu"], x => x.cpu, 1);
    eq(g.map(x => [x.key, x.cpu, x.pid, x.count]), [["a", 6, 2, 2]]);
});

test("procs: programs of one app are one row with the sum, sorted again", () => {
    const g = (key, name, mem, icon) => ({ key, name, mem, icon, pid: mem, count: 1 });
    const apps = Pc.byApp([g("game", "Game", 50, "g"), g("web", "Browser", 40, ""), g("web-helper", "Browser", 30, "b"), g("x", "X", 1, "")], ["mem"], a => a.mem);
    eq(apps.map(a => [a.name, a.mem, a.pid, a.count, a.icon, a.programs.join("+")]), [["Browser", 70, 40, 2, "b", "web+web-helper"], ["Game", 50, 50, 1, "g", "game"], ["X", 1, 1, 1, "", "x"]]);
});

test("procs: nvidia-smi pmon rows by the header's column names, whatever the driver branch prints", () => {
    const rows = [{ pid: 1234, name: "SomeGame.exe", sm: 12, fb: 512 }, { pid: 2345, name: "Steam Web Helper", sm: 0, fb: 64 }];
    eq(Pc.pmon(fixture("pmon-r550.txt")), rows);
    eq(Pc.pmon(fixture("pmon-r535.txt")), rows);
    eq(Pc.pmon(fixture("pmon-r470.txt")), rows);
    // No header (an error line, no card): nothing.
    eq(Pc.pmon("    0       1234     G     12      3      -      -    512   x\n"), []);
    eq(Pc.pmon("No devices were found\n"), []);
});

test("procs: desktop entry by the program its Exec runs", () => {
    const fx = { name: "Firefox", command: ["/usr/lib/firefox/firefox", "%u"] };
    const shellRun = { name: "Shell", command: ["sh", "run"] };
    const ix = Pc.execIndex([fx, shellRun, { name: "Broken", command: [] }], e => e.command);
    assert.equal(Pc.execEntry(ix, "/usr/lib/firefox/firefox").name, "Firefox");
    assert.equal(Pc.execEntry(ix, "firefox").name, "Firefox");
    assert.equal(Pc.execEntry(ix, "/opt/other/firefox").name, "Firefox");
    assert.equal(Pc.execEntry(ix, "sh").name, "Shell");
    assert.equal(Pc.execEntry(ix, "nope"), null);
    assert.equal(Pc.execEntry(ix, ""), null);
    const apps = Pc.nameIndex([{ id: "org.example.editor", name: "Editor" }, { id: "net.lutris.somestore-3", name: "Some.Store" }, { id: "some-sheet-editor", name: "The Sheet Editor" }, { id: "x", name: "Space_Miner - Deluxe" }]);
    assert.equal(Pc.namedEntry(apps, "editor").name, "Editor");
    assert.equal(Pc.namedEntry(apps, "Some.Store").name, "Some.Store");
    assert.equal(Pc.namedEntry(apps, "re"), null);
    // A Windows program's name against an id or a name written another way.
    assert.equal(Pc.namedEntry(apps, "SomeSheetEditor").name, "The Sheet Editor");
    assert.equal(Pc.namedEntry(apps, "SpaceMinerDeluxe").name, "Space_Miner - Deluxe");
    assert.equal(Pc.namedEntry(apps, "SomeSheet"), null);
});

test("procs: a name the kernel cut to 15 characters is completed from the program it runs", () => {
    assert.equal(Pc.fullName("SomeSheetEditor", ["/opt/wine/bin/wine64", "S:\\Games\\app 1\\SomeSheetEditorPlus.exe"]), "SomeSheetEditorPlus");
    assert.equal(Pc.fullName("SomeSheetEdi.ex", ["S:\\Games\\SomeSheetEdi.exe"]), "SomeSheetEdi");
    assert.equal(Pc.fullName("some-long-daemo", ["/usr/bin/some-long-daemon", "some-long-daemon --x"]), "some-long-daemon");
    assert.equal(Pc.fullName("Isolated Web Co", ["/usr/lib/firefox/firefox"]), "Isolated Web Co");
    assert.equal(Pc.fullName("short", ["/usr/bin/shorter"]), "short");
    assert.equal(Pc.fullName("SomeSheetEditor", undefined), "SomeSheetEditor");
});

test("network: nmcli terse escapes, active VPNs, what the icon shows", () => {
    eq([...N.splitTerse("a\\:b:c\\\\d:")], ["a:b", "c\\d", ""]);
    const c = N.parseConnections("Home:u1:802-11-wireless:wlp6s0:activated\nMullvad:u2:wireguard:wg0:activated\nWork:u3:vpn::\n");
    eq(N.activeVpns(c).map(v => v.name), ["Mullvad"]);
    eq(N.vpnStatus(true, false, false, "Mullvad"), "On · Mullvad");
    eq(N.vpnStatus(false, true, false, "Mullvad"), "Connecting… · Mullvad");
    eq(N.vpnStatus(false, false, true, "Mullvad"), "Failed · Mullvad");
    eq(N.vpnStatus(false, false, false, ""), "Off");
    eq(N.vpnStatus(false, true, false, "Office VPN", true, ""), "Signing in… · Office VPN");
    eq(N.vpnStatus(false, false, true, "Office VPN", false, "Sign-in cancelled"), "Sign-in cancelled · Office VPN");
    eq(["canceled", "timeout", "failed"].map(e => N.vpnFailLine(e, "")), ["Sign-in cancelled", "Sign-in timed out", "Sign-in failed"]);
    eq(N.vpnFailLine("", "Error: Connection activation failed: Secrets were required, but not provided."), "Needs a sign-in");
    eq(N.vpnFailLine("stopped", "Error: Timeout expired (180 seconds)"), "Timed out");
    eq(N.vpnFailLine("", "Error: Connection activation failed: The VPN service stopped unexpectedly."), "Failed to connect");
    assert.equal(N.kind({ wiredConnected: true, wifiConnected: true }), "ethernet");
    assert.equal(N.kind({ wifiConnecting: true }), "connecting");
    assert.equal(N.percent(0.62), 62);
    assert.equal(N.percent(62), 62);
    eq([N.wifiBars(10), N.wifiBars(30), N.wifiBars(80)], [1, 2, 3]);
    assert.equal(N.wifiIconName(false, false, 80), "wifi_off");
    assert.equal(N.wifiIconName(true, false, 30), "wifi_2_bar");
});

test("network: the password prompt's fields, checks and words", () => {
    eq(N.secretFields({ kind: "psk" }).map(f => f.key), ["psk"]);
    eq(N.secretFields({ kind: "eap", identity: "alice" }).map(f => [f.key, f.secret, f.value]), [["identity", false, "alice"], ["password", true, ""]]);
    eq(N.secretFields(null), []);
    const psk = { kind: "psk" };
    assert.equal(N.secretValid(psk, { psk: "1234567" }), false);
    assert.equal(N.secretValid(psk, { psk: "12345678" }), true);
    assert.equal(N.secretValid(psk, { psk: "x".repeat(64) }), false);
    assert.equal(N.secretValid(psk, { psk: "ab".repeat(32) }), true);
    assert.equal(N.secretValid({ kind: "wep" }, { "wep-key0": "abcde" }), true);
    assert.equal(N.secretValid({ kind: "wep" }, { "wep-key0": "abcdef" }), false);
    assert.equal(N.secretValid({ kind: "eap" }, { identity: "alice", password: "" }), false);
    assert.equal(N.secretValid({ kind: "eap" }, { identity: "alice", password: "x" }), true);
    assert.equal(N.secretValid(null, {}), false);
    assert.equal(N.secretTitle({ kind: "psk", ssid: "Home" }), "Home needs a password");
    assert.equal(N.secretTitle({ kind: "eap", ssid: "Office" }), "Sign in to Office");
    assert.match(N.secretLine({ kind: "psk", retry: true }), /didn't work/);
    // A VPN: the fields and labels the plugin's dialog or NetworkManager's hints named.
    const vpn = { kind: "vpn", name: "Work", line: "", fields: [{ key: "password", label: "Password", secret: true, value: "" }, { key: "x-dynamic-challenge-echo:Token", label: "Token", secret: false }] };
    eq(N.secretFields(vpn).map(f => [f.key, f.label, f.secret, f.value]), [["password", "Password", true, ""], ["x-dynamic-challenge-echo:Token", "Token", false, ""]]);
    assert.equal(N.secretValid(vpn, { password: "pw" }), false);
    assert.equal(N.secretValid(vpn, { password: "pw", "x-dynamic-challenge-echo:Token": "123456" }), true);
    assert.equal(N.secretValid({ kind: "vpn", fields: [] }, {}), false);
    assert.equal(N.secretTitle(vpn), "Sign in to Work");
    assert.match(N.secretLine(vpn), /asks for this/);
    assert.equal(N.secretLine({ ...vpn, line: "Enter the code from your app" }), "Enter the code from your app");
    assert.match(N.secretLine({ ...vpn, retry: true }), /didn't work/);
});

test("audio: hidden and stream devices left out, names, levels, volume clamp", () => {
    const nodes = [
        { name: "alsa_output.hdmi", isSink: true, audio: { volume: 0.5, muted: false }, properties: { "node.description": "LG TV" } },
        { name: "hidden", isSink: true, audio: { volume: 0.5 } },
        { name: "firefox", isSink: true, isStream: true, audio: { volume: 1 } },
        { name: "mic", isSink: false, audio: { volume: 1 } },
        { name: "no-audio", isSink: true }
    ];
    eq(A.devices(nodes, true, ["hidden"]).map(n => n.name), ["alsa_output.hdmi"]);
    eq(A.devices(nodes, true, []).map(n => n.name), ["alsa_output.hdmi", "hidden"]);
    eq(A.devices(nodes, false, []).map(n => n.name), ["mic"]);
    assert.equal(A.displayName(nodes[0]), "LG TV");
    assert.equal(A.displayName({ name: "bluez_output.x" }), "Bluetooth Audio");
    eq([A.level(null), A.level({ audio: { volume: 0.2 } }), A.level({ audio: { volume: 0.9 } }), A.level({ audio: { volume: 0.9, muted: true } })], [0, 1, 2, 0]);
    assert.equal(A.iconName({ audio: { volume: 0 } }), "volume_mute");
    assert.equal(A.clampPercent(150, 120, 0.3), 1.2);
    assert.equal(A.clampPercent("x", 100, 0.3), 0.3);
});

test("audio: a step at the end of the range changes nothing, unless it unmutes", () => {
    eq([A.atEnd(100, 100, false, 1), A.atEnd(0, 100, false, -1)], [true, true]);
    eq([A.atEnd(100, 100, false, -1), A.atEnd(0, 100, false, 1), A.atEnd(97, 100, false, 1)], [false, false, false]);
    eq([A.atEnd(100, 100, true, 1), A.atEnd(0, 100, true, -1)], [false, false]);
    // Above the top (set elsewhere) a step up brings it down to it; no player (-1) has no end.
    eq([A.atEnd(110, 100, false, 1), A.atEnd(-1, 100, false, -1)], [false, false]);
});

test("power: batteries as one, weighted by capacity; low threshold", () => {
    assert.equal(P.summary([], false, 20).available, false);
    const s = P.summary([{ energy: 10, energyCapacity: 50, percentage: 0.2 }, { energy: 40, energyCapacity: 50, percentage: 0.8, state: "charging" }], true, 20);
    eq(s, { available: true, level: 50, charging: true, pluggedIn: false, low: false });
    assert.equal(P.summary([{ percentage: 0.15 }], true, 20).low, true);
});

test("power: the charge limit from UPower's probe lines, and the battery line says limited", () => {
    const bat = "/org/freedesktop/UPower/devices/battery_BAT1";
    eq(P.chargeLimitFrom(bat + " b true b false u 0\n"), { paths: [bat], on: false, end: 0 });
    eq(P.chargeLimitFrom(bat + " b true b true u 80"), { paths: [bat], on: true, end: 80 });
    // No such property (an older UPower), a battery without it, nothing at all: no switch.
    eq(P.chargeLimitFrom(bat), { paths: [], on: false, end: 0 });
    eq(P.chargeLimitFrom(bat + " b false b false u 0"), { paths: [], on: false, end: 0 });
    eq(P.chargeLimitFrom(""), { paths: [], on: false, end: 0 });
    // Two batteries: on only when both are, the lower stop.
    eq(P.chargeLimitFrom("/a b true b true u 80\n/b b true b false u 60\n/c b false b false u 0").paths, ["/a", "/b"]);
    assert.equal(P.chargeLimitFrom("/a b true b true u 80\n/b b true b false u 60").on, false);
    assert.equal(P.chargeLimitFrom("/a b true b true u 80\n/b b true b true u 60").end, 60);
    assert.equal(P.chargeLimitText(80), "Stops charging at 80%");
    assert.match(P.chargeLimitText(0), /about 80%/);
    const s = (level, charging, pluggedIn) => ({ available: true, level, charging, pluggedIn, low: false });
    assert.equal(P.batteryLine(s(80, false, true), true), "80% · limited");
    assert.equal(P.batteryLine(s(100, false, true), false), "100% · not charging");
    assert.equal(P.batteryLine(s(64.4, true, true), true), "64% · charging");
    assert.equal(P.batteryLine(s(64, false, false), true), "64% · on battery");
    assert.equal(P.batteryLine({ available: false }, true), "");
});

test("power: the daemon's profiles from busctl, in order; who holds the active one", () => {
    const J = JSON.stringify;
    const answer = list => JSON.stringify({ type: "aa{sv}", data: list.map(p => ({ Profile: { type: "s", data: p }, Driver: { type: "s", data: "x" } })) });
    assert.equal(J(P.profilesFrom(answer(["performance", "power-saver", "balanced"]))), J(["power-saver", "balanced", "performance"]));
    assert.equal(J(P.profilesFrom(answer(["power-saver", "balanced"]))), J(["power-saver", "balanced"]));
    assert.equal(J(P.profilesFrom("")), J([]));
    assert.equal(J(P.profilesFrom("{}")), J([]));
    assert.equal(P.appName("com.feralinteractive.GameMode"), "GameMode");
    assert.equal(P.appName("gamemoded"), "gamemoded");
    assert.equal(P.appName(""), "Another app");
    assert.equal(P.holdLine([], "balanced"), "");
    assert.equal(P.holdLine([{ profile: "performance", app: "com.feralinteractive.GameMode", reason: "Game running" }], "performance"), "Held by GameMode · Game running");
    assert.equal(P.holdLine([{ profile: "performance", app: "a.b.One", reason: "" }, { profile: "power-saver", app: "a.b.Two", reason: "" }], "power-saver"), "Held by Two and 1 more");
});

test("power: battery warnings once per discharge", () => {
    const conf = { enabled: true, low: 20, critical: 10 };
    const at = (level, extra = {}) => ({ available: true, level, charging: false, pluggedIn: false, ...extra });
    const run = (levels, c = conf, st = { low: false, critical: false }) => levels.map(l => {
        const r = P.alertStep(st, typeof l === "number" ? at(l) : l, c);
        st = r.state;
        return r.send;
    });
    // fall below, stay below, plug in, fall again
    eq(run([50, 21, 20, 19, 15, 12, 10, 9, 5, 0.5, at(5, { pluggedIn: true }), at(6, { charging: true, pluggedIn: true }), 30, 20, 8]),
        ["", "", "low", "", "", "", "critical", "", "", "", "", "", "", "low", "critical"]);
    // a jump straight below both lines sends the critical one only
    eq(run([40, 7, 6]), ["", "critical", ""]);
    // critical never above low: 25 is clamped to the low line (15)
    eq(run([16, 15, 14], { enabled: true, low: 15, critical: 25 }), ["", "critical", ""]);
    // off: nothing, and a level crossed meanwhile is not announced once it is on
    const off = P.alertStep({ low: false, critical: false }, at(15), { ...conf, enabled: false });
    assert.equal(off.send, "");
    eq(run([14], conf, off.state), [""]);
    // no battery (a desktop), and a level not read yet (0): nothing
    assert.equal(P.alertStep({ low: false, critical: false }, P.summary([], true, 20), conf).send, "");
    assert.equal(P.alertStep({ low: false, critical: false }, at(0), conf).send, "");
    eq(P.alertMessage("critical", 9.6), { summary: "Battery critical", body: "10% left. Plug in now.", urgency: "critical", icon: "battery-empty" });
    assert.equal(P.alertMessage("low", 20).urgency, "normal");
});

test("brightness: brightnessctl and ddcutil output, ids of both, never fully dark", () => {
    const bl = B.parseBrightnessctl("intel_backlight,backlight,400,40%,1000\ninput3::capslock,leds,0,0%,1\ntpacpi::kbd_backlight,leds,1,50%,2\n");
    eq(bl.map(d => d.id), ["backlight:intel_backlight", "leds:tpacpi::kbd_backlight"]);
    const ddc = B.parseDdcDetect("Display 1\n   I2C bus:  /dev/i2c-7\n   DRM connector:    card1-DP-3\n   Monitor:   ZEN:ZEN PZ270Q:#123\n\nInvalid display\n   I2C bus:  /dev/i2c-9\n");
    eq(ddc.map(d => [d.id, d.connector, d.name]), [["ddc:i2c-7", "DP-3", "ZEN PZ270Q"]]);
    eq(B.parseVcp("VCP 10 C 60 100"), { value: 60, max: 100 });
    assert.equal(B.percent({ value: 400, max: 1000 }), 40);
    assert.equal(B.percent({ value: -1, max: 100 }), -1);
    assert.equal(B.rawFor({ class: "ddc", max: 100 }, 0), 1);
    assert.equal(B.rawFor({ class: "leds", max: 2 }, 0), 0);
    assert.equal(B.defaultDevice(ddc, "ddc:i2c-7"), "ddc:i2c-7");
    assert.equal(B.defaultDevice(bl.concat(ddc), ""), "backlight:intel_backlight");
    assert.equal(B.iconName({ class: "ddc" }, 80), "brightness_high");
});

test("media: playing beats paused, a paused one stays, titles without the site", () => {
    const p = (key, playing, extra = {}) => ({ key, identity: key, playing, stopped: false, canControl: true, ...extra });
    assert.equal(Med.pick([p("a", false), p("b", true)], "a", ""), "b");
    assert.equal(Med.pick([p("a", false), p("b", false)], "a", ""), "a");
    assert.equal(Med.pick([p("a", false, { stopped: true }), p("b", false)], "", "b"), "b");
    assert.equal(Med.pick([], "a", ""), "");
});

test("privacy: camera, screen and mic from Pipewire links; camera processes; screencast events", () => {
    const cam = { name: "v4l2_input.pci", mediaClass: "Video/Source" };
    const portal = { name: "xdpw", mediaClass: "Video/Source" };
    const mic = { name: "alsa_input", mediaClass: "Audio/Source" };
    const stream = (app, cls, muted = false) => ({ name: app, mediaClass: cls, muted, props: { "application.name": app } });
    const r = Pr.classify([
        { active: true, source: cam, target: stream("zoom", "Stream/Input/Video") },
        { active: true, source: portal, target: stream("obs", "Stream/Input/Video") },
        { active: true, source: mic, target: stream("discord", "Stream/Input/Audio") },
        { active: true, source: mic, target: stream("muted", "Stream/Input/Audio", true) },
        { active: true, source: mic, target: { name: "quickshell", mediaClass: "Stream/Input/Audio" } },
        { active: false, source: mic, target: stream("idle", "Stream/Input/Audio") }
    ]);
    eq(r, { screen: ["obs"], camera: ["zoom"], mic: ["discord"] });
    eq([...Pr.cameraProcesses("pipewire\nfirefox\n\nwireplumber\n")], ["firefox"]);
    const casts = Pr.castEvent({}, "1,monitor,DP-3");
    eq(Object.keys(casts), ["monitor,DP-3"]);
    eq(Object.keys(Pr.castEvent(casts, "0,monitor,DP-3")), []);
    // A window capture's stop names the title of that moment; window captures never count.
    eq(Object.keys(Pr.castEvent({}, "1,window,cast-target 0")), []);
    eq(Object.keys(Pr.castEvent(casts, "0,window,cast-target 1")), ["monitor,DP-3"]);
    // An unplugged monitor takes its cast along; the others stay.
    const two = Pr.castEvent(casts, "1,monitor,HDMI-A-1");
    eq(Object.keys(Pr.monitorGone(two, "DP-3")), ["monitor,HDMI-A-1"]);
    eq(Pr.castMonitors(two), ["DP-3", "HDMI-A-1"]);
});

test("notifications: rules as stored; do not disturb; history pruned", () => {
    const mute = { field: "appName", pattern: "launcher", matchType: "contains", action: "mute" };
    const info = { appName: "some-launcher", summary: "Update ready" };
    const p = No.policy([mute], info, 1, 0);
    assert.equal(p.popup, false);
    assert.equal(p.history, true);
    assert.equal(No.matches({ field: "summary", pattern: "^Upd", matchType: "regex" }, info), true);
    assert.equal(No.matches({ field: "summary", pattern: "", matchType: "contains" }, info), false);
    // An app that only gives its id: a rule takes that or the name the cards show.
    const byId = { appName: "org.example.chat", shownName: "Chat" };
    for (const [pattern, matchType, hit] of [["org.example.chat", "exact", true], ["chat", "exact", true], ["^Ch", "regex", true], ["mail", "contains", false]])
        assert.equal(No.matches({ field: "appName", pattern, matchType }, byId), hit, pattern);
    assert.equal(No.policy([{ ...mute, expiresAt: 5 }], info, 1, 10).popup, true);
    const critical = No.policy([], {}, 2, 0);
    assert.equal(No.showPopup(critical, true, true), true);
    assert.equal(No.showPopup(No.policy([], {}, 1, 0), true, true), false);
    const h = No.prune([{ time: 1 }, { time: 100 }, { time: 50 }], 2, 0, 200);
    eq(h.map(n => n.time), [100, 50]);
});

test("notifications: timeouts by urgency, the app's own when it gives one", () => {
    const conf = [5, 8, 0];
    assert.equal(No.timeoutMs(conf, 1, -1, true), 8000);
    assert.equal(No.timeoutMs(conf, 0, 0, true), 5000);
    assert.equal(No.timeoutMs(conf, 2, -1, true), 0);
    assert.equal(No.timeoutMs(conf, 1, 3000, true), 3000);
    assert.equal(No.timeoutMs(conf, 1, 3000, false), 8000);
    assert.equal(No.timeoutMs([5, "x", 0], 1, -1, true), 0);
});

test("notifications: pictures, icons, progress, stack tags, actions", () => {
    assert.equal(No.imageUrl("image://icon//tmp/shot.png"), "file:///tmp/shot.png");
    assert.equal(No.imageUrl("image://icon/dialog-information"), "");
    assert.equal(No.imageIconName("image://icon/dialog-information"), "dialog-information");
    assert.equal(No.imageIconName("image://icon//tmp/a.png"), "");
    assert.equal(No.imageUrl("image://qsimage/1/2"), "image://qsimage/1/2");
    assert.equal(No.imageUrl("/home/x.png"), "file:///home/x.png");
    assert.equal(No.imageUrl(""), "");
    assert.equal(No.appIconUrl("/usr/share/x.svg"), "file:///usr/share/x.svg");
    assert.equal(No.appIconUrl("firefox"), "");
    assert.equal(No.progress({ value: 140 }), 100);
    assert.equal(No.progress({ value: "42" }), 42);
    assert.equal(No.progress({}), -1);
    assert.equal(No.stackTag({ "x-dunst-stack-tag": "volume" }), "volume");
    assert.equal(No.stackTag(null), "");
    assert.equal(No.sameAs({ appName: "a", summary: "s", body: "b" }, { appName: "a", summary: "s", body: "b" }), true);
    assert.equal(No.sameAs({ appName: "a", summary: "s", body: "b" }, { appName: "a", summary: "s", body: "c" }), false);
    const acts = No.actions([{ identifier: "default", text: "Open" }, { identifier: "reply", text: "Reply" }, { identifier: "x", text: "" }]);
    eq(No.buttons(acts), [{ id: "reply", text: "Reply" }]);
});

test("notifications: fullscreen, ages, the morning, what history keeps, rules in words", () => {
    assert.equal(No.overFullscreen("never", 2), false);
    assert.equal(No.overFullscreen("critical", 2), true);
    assert.equal(No.overFullscreen("critical", 1), false);
    assert.equal(No.overFullscreen("always", 0), true);
    const now = new Date(2026, 11, 7, 14, 30).getTime();
    assert.equal(No.age(now - 20000, now), "now");
    assert.equal(No.age(now - 5 * 60000, now), "5 min");
    assert.equal(No.age(new Date(2026, 11, 7, 9, 5).getTime(), now), "09:05");
    assert.equal(No.age(new Date(2026, 11, 5, 9, 5).getTime(), now), "Sat 09:05");
    assert.equal(No.age(new Date(2026, 10, 20).getTime(), now), "20 Nov");
    // The time format of Region & Location.
    assert.equal(No.age(new Date(2026, 11, 5, 21, 5).getTime(), now, { timeFormat: "h:mm AP" }), "Sat 9:05 PM");
    // Day and month names in the language of dates.
    assert.equal(No.age(new Date(2026, 11, 5, 9, 5).getTime(), now, { locale: deDE }), "Sa. 09:05");
    assert.equal(No.age(new Date(2026, 10, 20).getTime(), now, { locale: deDE }), "20. Nov.");
    assert.equal(No.nextMorning(now), new Date(2026, 11, 8, 8).getTime());
    assert.equal(No.nextMorning(new Date(2026, 11, 7, 6).getTime()), new Date(2026, 11, 7, 8).getTime());
    const s = No.stored({ key: "k", time: 1, appName: "a", appIcon: "i", summary: "s", body: "b", urgency: 1, image: "image://qsimage/1", actions: [{ id: "x" }], read: true });
    eq(s, { key: "k", time: 1, appName: "a", appIcon: "i", summary: "s", body: "b", urgency: 1, image: "", read: true });
    const launcher = { field: "appName", pattern: "some-launcher", matchType: "exact", conditions: [{ field: "summary", pattern: "Update ready", matchType: "contains" }], action: "mute", urgency: "default", bypassDnd: false };
    assert.equal(No.describe(launcher), "App is “some-launcher”, summary contains “Update ready” → no popup");
    assert.equal(No.describe({ field: "body", pattern: "x", action: "ignore", urgency: "critical", bypassDnd: true }), "Text contains “x” → dropped, as critical, even with do not disturb");
});

test("notifications: what drift-notifications hands the bar (socket, entries, list order)", () => {
    assert.equal(No.socketPath("/run/user/1000"), "/run/user/1000/drift-notifications.sock");
    assert.equal(No.socketPath("/tmp"), "/tmp/drift-notifications.sock"); // Paths.runtime is /tmp without XDG_RUNTIME_DIR
    assert.equal(No.socketPath("/run/user/1000", "/tmp/t/n.sock"), "/tmp/t/n.sock");
    const live = { key: "k", time: 1, appName: "a", appIcon: "i", summary: "s", body: "b", urgency: 2, image: "image://qsimage/1", actions: [{ id: "default", text: "" }], progress: 40, read: false, live: true };
    eq(No.shared(live), { key: "k", time: 1, appName: "a", appIcon: "i", summary: "s", body: "b", urgency: 2, image: "", read: false, actions: [{ id: "default", text: "" }], canReply: false, replyHint: "", progress: 40, live: true });
    const gone = No.shared(Object.assign({}, live, { live: false, image: "file:///c/k.png" }));
    eq([gone.actions, gone.live, gone.image], [[], false, "file:///c/k.png"]);
    // Applies the steps to a copy, as NotifLink does to its ListModel.
    const apply = (have, want) => {
        const m = have.slice();
        for (const op of No.reorder(have, want)) {
            if (op[0] === "remove")
                m.splice(op[1], 1);
            else if (op[0] === "move")
                m.splice(op[2], 0, m.splice(op[1], 1)[0]);
            else
                m.splice(op[1], 0, op[2]);
        }
        return m;
    };
    for (const [have, want] of [[[], ["a", "b"]], [["a", "b", "c"], []], [["a", "b", "c"], ["n", "a", "b", "c"]], [["a", "b", "c"], ["b", "a", "c"]], [["a", "b", "c", "d"], ["d", "x", "b"]], [["a", "b"], ["a", "b"]]])
        eq(apply(have, want), want);
    eq(No.reorder(["a", "b"], ["a", "b"]), []);
    eq(No.reorder(["a", "b"], ["n", "a", "b"]), [["insert", 0, "n"]]);
});

test("weather: coordinates, MET symbols, day and night", () => {
    eq(W.parseCoords("52.52,13.40"), { lat: 52.52, lon: 13.4 });
    assert.equal(W.parseCoords("nonsense"), null);
    assert.equal(W.wmoFromSymbol("clearsky_day"), 0);
    // Berlin, midsummer noon UTC is day, midnight UTC is night.
    assert.equal(W.isDayAt(new Date(Date.UTC(2026, 5, 21, 11)), 52.5, 13.4), true);
    assert.equal(W.isDayAt(new Date(Date.UTC(2026, 5, 21, 23)), 52.5, 13.4), false);
});

test("weather: sun times at the horizon and at civil dusk (drift · Night Light's fade)", () => {
    const at = new Date(2026, 5, 21, 12), lat = 48.86, lon = 2.35;
    const sun = W.sunTimes(at, lat, lon), civil = W.sunTimes(at, lat, lon, -6);
    assert.ok(sun.rise < sun.set && civil.rise < sun.rise && civil.set > sun.set);
    const dusk = (civil.set - sun.set) / 60000;
    assert.ok(dusk > 30 && dusk < 50, String(dusk));
    const polar = W.sunTimes(at, 78.2, 15.6);
    assert.equal(polar.rise, null);
    assert.equal(polar.set, null);
});

test("audio: one entry per app that plays or records, its streams together", () => {
    const stream = (cls, props, volume, muted) => ({ name: "s", isStream: true, audio: { volume, muted }, properties: Object.assign({ "media.class": cls }, props) });
    const out = "Stream/Output/Audio", rec = "Stream/Input/Audio";
    const firefox = { "application.name": "Firefox", "application.process.binary": "firefox", "application.icon-name": "firefox" };
    const nodes = [
        stream(out, firefox, 0.4, false),
        stream(out, firefox, 0.7, false),
        stream(out, { "application.name": "Spotify", "application.process.binary": "spotify" }, 1, true),
        stream(rec, { "application.name": "Calls", "application.process.binary": "calls-app" }, 0.5, false),
        stream(out, { "application.name": "pavucontrol", "stream.monitor": "true" }, 1, false),
        { name: "alsa_output.pci", isStream: false, audio: { volume: 1, muted: false }, properties: { "media.class": "Audio/Sink" } },
        { name: "no-audio", isStream: true, audio: null, properties: { "media.class": out } }
    ];
    const playing = A.apps(nodes, false);
    eq(playing.map(a => [a.key, a.name, a.icon, a.input, a.nodes.length]), [["firefox", "Firefox", "firefox", false, 2], ["spotify", "Spotify", "spotify", false, 1]]);
    eq(A.apps(nodes, true).map(a => [a.name, a.input]), [["Calls", true]]);
    assert.equal(A.appVolume(playing[0]), 0.7);
    assert.equal(A.appMuted(playing[0]), false);
    assert.equal(A.appMuted(playing[1]), true);
    // A stream that ends leaves the node list: its app goes with it.
    eq(A.apps(nodes.slice(2), false).map(a => a.name), ["Spotify"]);
    eq(A.apps([], false), []);
    // A system sound is no app: its volume is the system sounds' one.
    eq(A.apps([{ name: "ping", isStream: true, audio: { volume: 1, muted: false }, properties: { "media.class": out, "application.name": "pw-play", "media.role": "Notification" } }], false), []);
});

test("system sounds: WirePlumber's volume for the role Notification, there and back", () => {
    const line = "update: id:0 key:'restore.stream.Output/Audio.media.role:Notification' value:'%' type:'Spa:String:JSON'";
    // As WirePlumber writes it, and as pavucontrol does.
    eq(A.systemSounds(line.replace("%", '{"volumes":[0.125000, 0.125000], "volume":1.000000, "mute":false, "channels":["FL", "FR"]}')), { volume: 0.5, muted: false });
    eq(A.systemSounds(line.replace("%", '{ "mute": true, "volumes": [ 1.0 ], "channels": [ "MONO" ] }')), { volume: 1, muted: true });
    assert.equal(A.systemSounds('Found "route-settings" metadata 42'), null);
    assert.equal(A.systemSounds(line.replace("media.role:Notification", "media.role:Music").replace("%", "{}")), null);
    assert.equal(A.systemSounds(line.replace("%", "{broken")), null);
    const cmd = A.systemSoundsCommand(0.4, true);
    eq(cmd.slice(0, 4), ["pw-metadata", "-n", "route-settings", "0"]);
    const back = A.systemSounds(`update: id:0 key:'${cmd[4]}' value:'${cmd[5]}' type:'${cmd[6]}'`);
    assert.ok(Math.abs(back.volume - 0.4) < 0.001 && back.muted);
    eq(A.playCommand("/a.oga", 0.5), ["pw-play", "--media-role=Notification", "--properties={ state.restore-props = false }", "--volume=0.125000", "/a.oga"]);
    for (const v of [0, 0.5, 1])
        assert.ok(A.systemSoundsCommand(v, false)[5].match(/\d[\d.]*/g).every(n => n.includes(".")), "WirePlumber takes no whole numbers");
});
