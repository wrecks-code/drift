pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import "power.js" as P

// Laptop battery (all laptop batteries as one), its charge limit and the power profile.
RefCounted {
    id: root

    readonly property var batteries: active ? UPower.devices.values.filter(d => d.isLaptopBattery) : []
    // Whether this machine is a laptop: UPower lists a laptop battery. The one check for the Battery
    // card (drift · Power) and the Lid card (drift · Screen & Sleep) of the settings.
    readonly property bool isLaptop: batteries.length > 0
    readonly property bool onBattery: active && UPower.onBattery
    readonly property var summary: P.summary(batteries.map(b => ({
                percentage: b.percentage,
                energy: b.energy,
                energyCapacity: b.energyCapacity,
                state: b.state === UPowerDeviceState.Charging ? "charging" : ""
            })), onBattery, ServiceSettings.batteryLowThreshold)

    // Each with its "no battery" value as the fallback: when a reload tears the old bar down, its
    // last references go, `active` turns false and these re-evaluate while the old engine is being
    // destroyed; `summary` (a JS object in a var) can then read back without its fields, which
    // logged "Unable to assign [undefined]" five times.
    readonly property bool batteryAvailable: summary?.available ?? false
    readonly property real level: summary?.level ?? 0
    readonly property bool charging: summary?.charging ?? false
    readonly property bool pluggedIn: summary?.pluggedIn ?? !onBattery
    readonly property bool low: summary?.low ?? false

    // ---- charge limit (UPower's charge threshold) ----

    // UPower 1.90+ stops charging below full on batteries whose firmware can (ChargeThresholdSupported)
    // and keeps the switch across restarts itself; switching it needs no root (polkit asks when the
    // machine's rules want it). { paths, on, end } (power.js chargeLimitFrom).
    property var chargeLimit: P.chargeLimitFrom("")
    readonly property bool chargeLimitAvailable: active && (chargeLimit?.paths?.length ?? 0) > 0
    readonly property bool chargeLimitEnabled: chargeLimitAvailable && (chargeLimit?.on ?? false)
    readonly property string chargeLimitText: P.chargeLimitText(chargeLimit?.end ?? 0)
    readonly property bool chargeLimitBusy: setLimit.running
    // "77% · charging", "80% · limited", …; "" without a battery.
    // UPower's estimate for all batteries as one (its display device), in seconds; 0: none yet.
    readonly property real timeToEmpty: active ? (UPower.displayDevice?.timeToEmpty ?? 0) : 0
    readonly property real timeToFull: active ? (UPower.displayDevice?.timeToFull ?? 0) : 0
    // "2 h 10 min left", "full in 40 min"; "" when UPower can't tell.
    readonly property string timeLeft: P.timeLeft(summary, timeToEmpty, timeToFull)
    readonly property string batteryLine: P.batteryLineWithTime(summary, chargeLimitEnabled, timeToEmpty, timeToFull)

    function setChargeLimit(on) {
        if (!chargeLimitAvailable || setLimit.running)
            return;
        setLimit.command = ["sh", "-c", 'v=$1; shift; for p; do busctl --system call org.freedesktop.UPower "$p" org.freedesktop.UPower.Device EnableChargeThreshold b "$v" || exit 1; done', "sh", on ? "true" : "false"].concat(chargeLimit.paths);
        setLimit.running = true;
    }
    function probeChargeLimit() {
        limitProbe.running = false;
        limitProbe.running = true;
    }
    // The firmware stops or resumes charging at the limit; the switch may have been set elsewhere.
    onChargingChanged: if (active)
        probeChargeLimit()
    onPluggedInChanged: if (active)
        probeChargeLimit()
    Process {
        id: limitProbe
        command: ["sh", "-c", "busctl --system call org.freedesktop.UPower /org/freedesktop/UPower org.freedesktop.UPower EnumerateDevices 2>/dev/null | tr ' ' '\\n' | tr -d '\"' | grep '^/.*/battery_' | while read -r p; do echo \"$p\" $(busctl --system get-property org.freedesktop.UPower \"$p\" org.freedesktop.UPower.Device ChargeThresholdSupported ChargeThresholdEnabled ChargeEndThreshold 2>/dev/null); done"]
        stdout: StdioCollector {
            onStreamFinished: root.chargeLimit = P.chargeLimitFrom(root.active ? text : "")
        }
    }
    Process {
        id: setLimit
        onExited: root.probeChargeLimit()
    }

    // ---- power profiles (power-profiles-daemon) ----

    // The profiles the daemon offers, in the order power-saver, balanced, performance; [] without
    // the daemon (Quickshell cannot tell a missing daemon from one on "balanced", busctl can).
    property var profiles: []
    readonly property bool profilesAvailable: profiles.length > 0
    // "power-saver" | "balanced" | "performance"; "" without the daemon.
    readonly property string profile: !active || !profilesAvailable ? "" : P.PROFILES[PowerProfiles.profile] ?? "balanced"
    // Other programs holding a profile (GameMode, a power-saving tool): [{ profile, app, reason }].
    // Setting a profile here releases them, as the daemon does.
    readonly property var holds: !active || !profilesAvailable ? [] : Array.prototype.map.call(PowerProfiles.holds, h => ({
                    profile: P.PROFILES[h.profile] ?? "",
                    app: h.applicationId,
                    reason: h.reason
                }))
    readonly property string holdLine: P.holdLine(holds, profile)

    function setProfile(name) {
        if (profiles.indexOf(name) < 0)
            return;
        PowerProfiles.profile = name === "power-saver" ? PowerProfile.PowerSaver : (name === "performance" ? PowerProfile.Performance : PowerProfile.Balanced);
    }

    // Asks the daemon which profiles it has, each time something starts using the service and when
    // Quickshell sees the performance profile come or go.
    function probeProfiles() {
        probe.running = false;
        probe.running = true;
    }
    onActiveChanged: if (active) {
        probeProfiles();
        probeChargeLimit();
    }
    Connections {
        target: root.active ? PowerProfiles : null
        function onHasPerformanceProfileChanged() {
            root.probeProfiles();
        }
    }
    Process {
        id: probe
        command: ["busctl", "--system", "--json=short", "get-property", "org.freedesktop.UPower.PowerProfiles", "/org/freedesktop/UPower/PowerProfiles", "org.freedesktop.UPower.PowerProfiles", "Profiles"]
        stdout: StdioCollector {
            onStreamFinished: root.profiles = root.active ? P.profilesFrom(text) : []
        }
    }
}
