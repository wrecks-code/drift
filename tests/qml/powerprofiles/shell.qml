import QtQuick
import Quickshell
import Quickshell.Io
import "kit/services" as K
import "parts/quickSettings"
import "parts/quickSettings/defaults.js" as D
import "parts/power" as PowerPart
import "parts/idle" as IdlePart
import "parts/deviceBatteries" as DevicePart
import "parts/deviceBatteries/defaults.js" as DeviceD
import "kit/qs/look.js" as L

// Headless test: Quick Settings' power profile and Quick Settings' battery icon against
// fake_power.py (power-profiles-daemon and UPower) on a bus of its own that stands in for the
// system bus: never the machine's daemons. `drift test powerprofiles` runs it three times:
// DRIFT_FAKE_PROFILES three profiles, two (no performance), none (no daemon); DRIFT_FAKE_BATTERY
// with a laptop battery or without.
ShellRoot {
    // Carried across the reload in t.done(); a direct child of ShellRoot, or the
    // reload does not carry it.
    PersistentProperties {
        id: keep
        reloadableId: "powerprofiles-test"
        property bool reloaded: false
        property int pass: 0
        property int fail: 0
    }

    TestRun {
        id: run
        // Each step waits for its condition; past this it runs anyway, so its checks fail.
        patience: 8000
        // After the last step: the reload, then the result (t.done).
        finishing: () => {
            t.done();
            return true;
        }
    }

    Item {
        id: t

        readonly property var want: (Quickshell.env("DRIFT_FAKE_PROFILES") || "").split(",").filter(p => p !== "")
        readonly property bool battery: Quickshell.env("DRIFT_FAKE_BATTERY") === "1"
        readonly property bool limit: Quickshell.env("DRIFT_FAKE_CHARGE_LIMIT") === "1"
        readonly property string mode: want.length + " profiles, " + (battery ? "battery" : "no battery")

        function check(name, ok, info) {
            run.check(mode + ": " + name, ok, info);
        }
        // The checks run, then the config reloads once (`keep`) and the new generation looks
        // again: the old one's teardown (the services lose their last reference) is in the log the
        // suite scans for noise too ("Unable to assign", TypeError), with a battery and without.
        // No reload popup: it needs a window backend (an ERROR line offscreen).
        Connections {
            target: Quickshell
            function onReloadCompleted() {
                Quickshell.inhibitReloadPopup();
            }
        }
        function done() {
            if (!keep.reloaded) {
                keep.reloaded = true;
                keep.pass = run.pass;
                keep.fail = run.fail;
                Quickshell.reload(false);
                return;
            }
            console.log("DRIFT-TEST RESULT pass=" + run.pass + " fail=" + run.fail);
            Qt.exit(run.fail > 0 ? 1 : 0);
        }

        function byName(item, name) {
            if (!item)
                return null;
            if (item.objectName === name)
                return item;
            for (const c of item.children) {
                const hit = byName(c, name);
                if (hit)
                    return hit;
            }
            return null;
        }

        // A busctl call on the private bus, as another program on the machine would make it.
        property string busOut: ""
        Process {
            id: bus
            stdout: StdioCollector {
                onStreamFinished: t.busOut = text.trim()
            }
        }
        function busctl(args) {
            busOut = "";
            bus.command = ["busctl", "--system"].concat(args);
            bus.running = true;
        }
        readonly property var ppd: ["org.freedesktop.UPower.PowerProfiles", "/org/freedesktop/UPower/PowerProfiles", "org.freedesktop.UPower.PowerProfiles"]

        width: 400
        height: 600

        Status {
            id: status
            conf: D.defaults
        }
        Popout {
            id: quick
            width: 400
            status: status
        }
        PowerPage {
            id: powerPage
            width: 400
        }
        // The settings pages whose cards only a laptop gets.
        PowerPart.Settings {
            id: powerSettings
            width: 400
            height: 600
        }
        IdlePart.Settings {
            id: idleSettings
            width: 400
            height: 600
        }
        readonly property Item limitRow: byName(powerPage, "chargeLimit")
        readonly property var bat: ["org.freedesktop.UPower", "/org/freedesktop/UPower/devices/battery_BAT1", "org.freedesktop.UPower.Device"]

        readonly property Item control: byName(quick, "powerProfile")
        function segment(p) {
            return byName(control, "profile-" + p);
        }

        Component.onCompleted: keep.reloaded ? afterReload() : firstRun()
        function afterReload() {
            run.pass = keep.pass;
            run.fail = keep.fail;
            run.steps([[() => K.Power.batteryAvailable === t.battery && JSON.stringify(K.Power.profiles) === JSON.stringify(t.want), () => {
                        t.check("after a reload: the service reads the same battery and profiles", K.Power.batteryAvailable === t.battery && JSON.stringify(K.Power.profiles) === JSON.stringify(t.want), K.Power.batteryAvailable + " " + JSON.stringify(K.Power.profiles));
                    }]]);
        }
        // The charge limit: a switch only where the battery has one; it sets UPower's. Runs
        // first (the no-daemon case ends the queue early).
        function limitSteps() {
            if (!t.limit)
                return [[() => JSON.stringify(K.Power.profiles) === JSON.stringify(t.want) && !!t.limitRow, () => {
                            t.check("no charge limit on this battery: no switch", !K.Power.chargeLimitAvailable && !!t.limitRow && !t.limitRow.visible, K.Power.chargeLimitAvailable);
                            K.Power.setChargeLimit(true);
                        }],
                        // step-exempt: the switch must NOT come on in this time
                        [400, () => {
                            t.check("and nothing to switch on", !K.Power.chargeLimitEnabled);
                        }]];
            return [[() => K.Power.chargeLimitAvailable && !!t.limitRow && t.limitRow.visible && K.Power.batteryLine !== "", () => {
                        t.check("the charge limit switch shows where the battery has one", K.Power.chargeLimitAvailable && !!t.limitRow && t.limitRow.visible, K.Power.chargeLimitAvailable);
                        t.check("it starts off, the battery line and the stop level say so", !K.Power.chargeLimitEnabled && !t.limitRow.current && K.Power.batteryLine === "64% · on battery · 4 h left" && K.Power.timeLeft === "4 h left" && K.Power.chargeLimitText.indexOf("about 80%") > 0, K.Power.batteryLine);
                        t.limitRow.clicked();
                    }], [() => K.Power.chargeLimitEnabled && t.limitRow.button === "Turn off", () => {
                        t.check("a click switches the limit on", K.Power.chargeLimitEnabled && t.limitRow.current && t.limitRow.button === "Turn off", K.Power.chargeLimitEnabled);
                        t.busctl(["get-property"].concat(t.bat, ["ChargeThresholdEnabled"]));
                    }], [() => t.busOut !== "", () => {
                        t.check("UPower has it", t.busOut === "b true", t.busOut);
                        t.limitRow.buttonClicked();
                    }], [() => !K.Power.chargeLimitEnabled && t.limitRow.button === "Turn on", () => {
                        t.check("its button switches it off again", !K.Power.chargeLimitEnabled && t.limitRow.button === "Turn on", K.Power.chargeLimitEnabled);
                    }]];
        }
        // The devices around the computer: with DRIFT_FAKE_DEVICES (the runs with a charge limit) a
        // mouse, a keyboard and a controller, else none.
        function deviceSteps() {
            const P = K.Peripherals;
            const brief = () => P.devices.map(d => d.name + " " + d.kind + " " + (d.word || d.level) + (d.charging ? " charging" : "")).join("; ");
            if (!t.limit)
                return [[() => K.Power.batteryAvailable === t.battery, () => {
                            t.check("no device: no list, no pill; the laptop's own battery is not one", P.devices.length === 0 && !devicePill.shown && t.byName(quick, "devices")?.visible === false, brief());
                        }]];
            const want = "Wireless Controller controller 80 charging; Office Mouse mouse Normal; Travel Keyboard keyboard 12";
            return [[() => run.layOut(devicePill) || (brief() === want && devicePill.implicitWidth > 0), () => {
                        t.check("the devices UPower lists, a word where the percentage is made up", brief() === want, brief());
                        t.check("the pill: the controller and the one that runs low", devicePill.inBar.map(d => d.kind).join() === "controller,keyboard", devicePill.inBar.map(d => d.kind).join());
                        t.check("Quick Settings lists them all", t.byName(quick, "devices").visible && t.byName(quick, "devices").live === 3, t.byName(quick, "devices").live);
                        t.check("nobody asked for warnings: none", Object.keys(P.told).length === 0);
                        P.fake = [];
                    }], [() => !devicePill.shown, () => {
                        P.send = m => t.warned = t.warned.concat([m.summary + " " + m.body]);
                        P.addRef(["alerts"]);
                        P.fake = null;
                    }], [() => t.warned.length > 0, () => {
                        t.check("with the widget on the bar: one warning, about the keyboard", t.warned.join() === "Travel Keyboard: battery low 12% left", t.warned.join());
                        P.addRef(["alerts"]);
                        P.removeRef(["alerts"]);
                        P.removeRef(["alerts"]);
                        t.check("a second bar warns no second time", t.warned.length === 1, t.warned.join());
                        P.fake = [];
                    }], [() => !devicePill.shown, () => {
                        t.check("they go: no pill, no list", !devicePill.shown && !t.byName(quick, "devices").visible);
                        P.fake = null;
                    }]];
        }
        property var warned: []
        DevicePart.BatteryPill {
            id: devicePill
            look: L.defaults
            conf: DeviceD.defaults
            devices: K.Peripherals.devices
        }
        function firstRun() {
            run.steps(deviceSteps().concat(limitSteps()).concat([[() => JSON.stringify(K.Power.profiles) === JSON.stringify(t.want), () => {
                        t.check("the service reads the daemon's profiles", JSON.stringify(K.Power.profiles) === JSON.stringify(t.want), JSON.stringify(K.Power.profiles));
                        t.check("the control shows only where the daemon runs", !!t.control && t.control.visible === t.want.length > 0);
                        t.check("one segment per offered profile", ["power-saver", "balanced", "performance"].every(p => !!t.segment(p) === t.want.includes(p)), ["power-saver", "balanced", "performance"].map(p => !!t.segment(p)).join());
                        // The same Segments as the Performance tabs: Left and Right step, Home and End go to the ends.
                        const segs = t.byName(t.control, "profileSegments");
                        const n = t.want.length;
                        t.check("the profiles take Segments' keys: Left, Right, Home, End", n < 2 || (!!segs && [segs.target(Qt.Key_Left, 0), segs.target(Qt.Key_Right, 0), segs.target(Qt.Key_Right, n - 1), segs.target(Qt.Key_Home, n - 1), segs.target(Qt.Key_End, 0)].join() === [0, 1, n - 1, 0, n - 1].join()), !!segs);
                        t.check("the battery icon shows by default exactly where a laptop battery is", status.isGroupVisible("battery") === t.battery && K.Power.batteryAvailable === t.battery, K.Power.batteryAvailable);
                        const bc = t.byName(powerSettings, "batteryCard"), lc = t.byName(idleSettings, "lidCard");
                        t.check("the Battery and Lid cards exist on their pages", !!bc && !!lc);
                        t.check("a laptop battery is what makes a laptop", K.Power.isLaptop === t.battery, K.Power.isLaptop);
                        t.check("the Battery card shows exactly on a laptop", !!bc && bc.visible === t.battery, bc && bc.visible);
                        t.check("the Lid card shows exactly on a laptop", !!lc && lc.visible === t.battery, lc && lc.visible);
                        status.conf = Object.assign({}, D.defaults, { showBatteryIcon: false });
                        t.check("a stored choice against the battery icon stays", !status.isGroupVisible("battery"));
                        status.conf = D.defaults;
                        if (t.want.length === 0) {
                            t.check("no daemon: no profile, nothing to set", K.Power.profile === "" && K.Power.holdLine === "");
                            K.Power.setProfile("performance");
                            run.queue = [];
                            return;
                        }
                        t.check("the active profile is filled: balanced at the start", t.segment("balanced").on && !t.segment("power-saver").on && K.Power.profile === "balanced", K.Power.profile);
                        t.control.picked("power-saver");
                    }], [() => K.Power.profile === "power-saver", () => {
                        t.check("a click sets the profile in the daemon", K.Power.profile === "power-saver" && t.segment("power-saver").on && !t.segment("balanced").on, K.Power.profile);
                        t.busctl(["get-property"].concat(t.ppd, ["ActiveProfile"]));
                    }], [() => t.busOut !== "", () => {
                        t.check("the daemon has it", t.busOut === 's "power-saver"', t.busOut);
                        if (t.want.includes("performance"))
                            t.busctl(["call"].concat(t.ppd, ["HoldProfile", "sss", "performance", "Game running", "com.feralinteractive.GameMode"]));
                        else
                            t.busctl(["call"].concat(t.ppd, ["HoldProfile", "sss", "power-saver", "Battery low", "org.example.Saver"]));
                    }], [() => K.Power.holdLine !== "", () => {
                        const held = t.want.includes("performance") ? "performance" : "power-saver";
                        const line = t.want.includes("performance") ? "Held by GameMode · Game running" : "Held by Saver · Battery low";
                        t.check("a profile another program holds shows as held", K.Power.profile === held && t.segment(held).on && K.Power.holdLine === line && t.byName(t.control, "profileHold").visible, K.Power.profile + " / " + K.Power.holdLine);
                        t.control.picked("balanced");
                    }], [() => K.Power.profile === "balanced" && K.Power.holdLine === "", () => {
                        t.check("picking a profile releases the hold", K.Power.profile === "balanced" && K.Power.holdLine === "" && !t.byName(t.control, "profileHold").visible, K.Power.profile + " / " + K.Power.holdLine);
                        K.Power.setProfile("turbo");
                        if (!t.want.includes("performance"))
                            K.Power.setProfile("performance");
                    }],
                    // step-exempt: no profile the daemon does not offer may be asked for in this time
                    [300, () => {
                        t.check("a profile the daemon does not offer is never asked for", K.Power.profile === "balanced", K.Power.profile);
                    }]]))
        }
    }
}
