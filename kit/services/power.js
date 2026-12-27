.pragma library
.import "../bar/duration.js" as Dur

// Laptop batteries as one: { available, level (0..100), charging, pluggedIn, low }.
// batteries: [{ percentage (0..1), energy, energyCapacity, state ("charging", …) }].
function summary(batteries, onBattery, lowThreshold) {
    const list = batteries || [];
    if (list.length === 0)
        return { available: false, level: 0, charging: false, pluggedIn: !onBattery, low: false };
    const cap = list.reduce((s, b) => s + (b.energyCapacity > 0 ? b.energyCapacity : 0), 0);
    const level = cap > 0 && list.every(b => b.energyCapacity > 0)
        ? list.reduce((s, b) => s + b.energy, 0) / cap * 100
        : list.reduce((s, b) => s + (b.percentage || 0), 0) / list.length * 100;
    const rounded = Math.round(Math.max(0, Math.min(100, level)) * 10) / 10;
    return {
        available: true,
        level: rounded,
        charging: list.some(b => b.state === "charging"),
        pluggedIn: !onBattery,
        low: rounded > 0 && rounded <= (lowThreshold > 0 ? lowThreshold : 20)
    };
}

// Battery warnings, once per discharge. state: { low, critical } (true = already sent), kept by the
// caller between calls. summary: the result of summary(). conf: { enabled, low, critical } with
// the thresholds in percent. Returns { state, send }: send is "low", "critical" or "" (nothing).
// Plugging in (or no battery at all) clears both. The critical line never sits above the low one,
// and a level that jumps below both sends only the critical warning. While the switch is off
// nothing is sent, but the levels already crossed are remembered: turning it on later does not
// warn about a battery that dropped long ago.
function alertStep(state, summary, conf) {
    const none = { low: false, critical: false };
    if (!summary || !summary.available || summary.pluggedIn || summary.charging)
        return { state: none, send: "" };
    // The thresholds come read with parts/power/defaults.js (DS.read), the one place they are written.
    const low = conf.low;
    const critical = Math.min(conf.critical, low);
    const next = { low: state.low, critical: state.critical };
    let send = "";
    if (summary.level > 0 && summary.level <= critical && !state.critical) {
        next.critical = next.low = true;
        send = "critical";
    } else if (summary.level > critical && summary.level <= low && !state.low) {
        next.low = true;
        send = "low";
    }
    return { state: next, send: conf.enabled ? send : "" };
}

// What the critical warning leads to (parts/power `batteryCriticalAction`): "suspend",
// "hibernate" or "off", and how long after the warning (ms).
var CRITICAL_ACTIONS = ["off", "suspend", "hibernate"];
var CRITICAL_GRACE_MS = 60000;

// Whether the critical action still applies when its time comes: on battery, not charging, at or
// below the critical line (plugging in during the grace time stops it).
function stillCritical(summary, conf) {
    if (!summary || !summary.available || summary.pluggedIn || summary.charging)
        return false;
    return summary.level > 0 && summary.level <= Math.min(conf.critical, conf.low);
}

// The command of the critical action, [] for none.
function criticalCommand(action) {
    return action === "suspend" || action === "hibernate" ? ["systemctl", action] : [];
}

// The notification for a warning: { summary, body, urgency (notify-send's word), icon }; `action` the
// critical action that follows ("off" or missing: none).
function alertMessage(kind, level, action) {
    const pct = Math.round(level) + "%";
    if (kind === "critical" && (action === "suspend" || action === "hibernate"))
        return { summary: "Battery critical", body: pct + " left. Plug in, or the PC " + (action === "suspend" ? "suspends" : "hibernates") + " in a minute.", urgency: "critical", icon: "battery-empty" };
    if (kind === "critical")
        return { summary: "Battery critical", body: pct + " left. Plug in now.", urgency: "critical", icon: "battery-empty" };
    return { summary: "Battery low", body: pct + " left.", urgency: "normal", icon: "battery-caution" };
}

// ---- charge limit (UPower's charge threshold) ----

// The batteries whose charge limit UPower can switch, from the probe's lines
// "<object path> b <ChargeThresholdSupported> b <ChargeThresholdEnabled> u <ChargeEndThreshold>"
// (Power.qml): { paths, on, end }. A line with less (an older UPower, a busctl error) is a battery
// without it. on: every one of them has it on. end: where charging stops in percent, when UPower
// knows it; 0 when the battery decides (Lenovo's conservation mode: about 80).
function chargeLimitFrom(text) {
    const paths = [];
    let on = true;
    let end = 0;
    String(text || "").split("\n").forEach(line => {
        const f = line.trim().split(/\s+/);
        if (f.length < 7 || f[1] !== "b" || f[2] !== "true")
            return;
        paths.push(f[0]);
        on = on && f[4] === "true";
        const e = Number(f[6]);
        if (e > 0 && e <= 100)
            end = end > 0 ? Math.min(end, e) : e;
    });
    return { paths: paths, on: paths.length > 0 && on, end: end };
}

// Where charging stops, as a sentence's start: "Stops at 80%" or the battery's own level.
function chargeLimitText(end) {
    return end > 0 ? "Stops charging at " + end + "%" : "Stops charging at the level the laptop sets, about 80%";
}

// The battery as one line: "77% · charging", "80% · limited" (plugged in, held by the charge
// limit), "100% · not charging", "64% · on battery"; "" without a battery.
function batteryLine(summary, limitOn) {
    if (!summary || !summary.available)
        return "";
    const pct = Math.round(summary.level) + "%";
    if (summary.charging)
        return pct + " · charging";
    if (summary.pluggedIn)
        return pct + " · " + (limitOn ? "limited" : "not charging");
    return pct + " · on battery";
}

// The time left as UPower estimates it, in the kit's duration words: "2 h 10 min left" on
// battery, "full in 40 min" while charging; "" when UPower gives none (0: it can't tell yet).
// toEmpty / toFull: UPower's TimeToEmpty / TimeToFull in seconds.
function timeLeft(summary, toEmpty, toFull) {
    if (!summary || !summary.available)
        return "";
    if (summary.charging)
        return toFull > 0 ? "full in " + Dur.spoken(toFull * 1000, 2, "min") : "";
    if (!summary.pluggedIn)
        return toEmpty > 0 ? Dur.spoken(toEmpty * 1000, 2, "min") + " left" : "";
    return "";
}

// The battery line with the time left after it: "64% · on battery · 2 h 10 min left".
function batteryLineWithTime(summary, limitOn, toEmpty, toFull) {
    const line = batteryLine(summary, limitOn);
    const left = timeLeft(summary, toEmpty, toFull);
    return line && left ? line + " · " + left : line;
}

// ---- power profiles (power-profiles-daemon) ----

// The daemon's profiles in the order Quick Settings shows them.
var PROFILES = ["power-saver", "balanced", "performance"];
var PROFILE_LABELS = { "power-saver": "Power saver", "balanced": "Balanced", "performance": "Performance" };
var PROFILE_ICONS = { "power-saver": "energy_savings_leaf", "balanced": "balance", "performance": "speed" };

// The profiles the daemon offers, from `busctl --json=short get-property … Profiles`, in PROFILES
// order. [] when there is no daemon (busctl fails: empty text) or the answer is not what we know.
function profilesFrom(text) {
    let data;
    try {
        data = JSON.parse(text).data;
    } catch (e) {
        return [];
    }
    if (!Array.isArray(data))
        return [];
    const offered = data.map(p => p && p.Profile && p.Profile.data);
    return PROFILES.filter(p => offered.indexOf(p) >= 0);
}

// An application id as a person reads it: "com.feralinteractive.GameMode" -> "GameMode".
function appName(id) {
    const s = String(id || "").trim();
    if (s === "")
        return "Another app";
    const bits = s.split(".");
    return bits.length > 2 ? bits[bits.length - 1] : s;
}

// What holds the active profile, as one line: "" when nothing does. holds: [{ profile, app, reason }]
// as the daemon lists them (ActiveProfileHolds); the one holding the active profile is named.
function holdLine(holds, active) {
    const list = holds || [];
    if (list.length === 0)
        return "";
    const own = list.filter(h => h.profile === active);
    const named = own.length > 0 ? own[0] : list[0];
    const more = list.length - 1;
    return "Held by " + appName(named.app) + (more > 0 ? " and " + more + " more" : "") + (named.reason ? " · " + named.reason : "");
}
