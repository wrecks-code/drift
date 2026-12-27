import QtQuick
import Quickshell
import Quickshell.Io
import "kit/services"

// Headless test: the OSD's brightness keys. A folder stands in for /sys/class (HOME/sys) and
// brightnessctl is a stub that logs to HOME/calls.log. The service must run only from the key until
// the popup is gone (no process every 5 s for the rest of the session), the value must come from the
// file, and the first popup after a pause must show the value of now, not the old one. The
// keyboard light steps by level, a plugged-in monitor and a re-dock (new bus) are found again.
ShellRoot {
    Item {
        id: t

        property var cards: []
        readonly property string home: Quickshell.env("HOME")

        TestRun {
            id: run
        }
        function check(name, ok, info) {
            run.check(name, ok, info);
        }
        // How often each command ran: brightnessctl's reads ("-m -l") and everything else.
        property string log: ""
        function count(what) {
            return t.log.split("\n").filter(l => l.startsWith(what)).length;
        }
        FileView {
            id: calls
            path: t.home + "/calls.log"
            blockLoading: true
            printErrors: false
        }
        function readLog() {
            calls.reload();
            calls.waitForJob();
            log = calls.text();
        }
        Process {
            id: writer
        }
        Process {
            id: detectWriter
        }
        // What `ddcutil detect` lists from now on: one monitor on `bus` at `connector`.
        function plugIn(bus, connector) {
            const block = "Display 1\\n   I2C bus:  /dev/i2c-" + bus + "\\n   DRM connector:    card1-" + connector + "\\n   Monitor:          GSM:LG TEST:1\\n";
            detectWriter.command = ["sh", "-c", "printf '" + block + "' >" + t.home + "/ddc-detect"];
            detectWriter.running = true;
        }
        function setRaw(n) {
            writer.command = ["sh", "-c", "echo " + n + " >" + t.home + "/sys/backlight/fake/actual_brightness"];
            writer.running = true;
        }

        Events {
            id: events
            onPopup: d => t.cards = t.cards.concat([d.text])
        }
        ServiceRef {
            id: bar
            service: Brightness
            active: false
        }

        // How often `what` is in the log now (read again first).
        function logged(what) {
            readLog();
            return count(what);
        }
        // Each step waits for what it checks: the card, the log line, the service let go.
        // One fixed wait: the quiet stretch in which no process may start.
        Component.onCompleted: run.steps([[() => Config.conf.brightnessStep > 0, () => {
                // The step is in the OSD's settings (read at start): a key before that adds NaN.
                Brightness.sysfsRoot = t.home + "/sys";
                t.check("nothing holds the service before a key", !Brightness.active);
                events.brightness(1);
            }], [() => t.cards.length >= 1, () => {
                readLog();
                t.check("the first key shows the value of the file plus a step", t.cards.length === 1 && t.cards[0] === "45%", JSON.stringify(t.cards));
                t.check("the first key found the devices with one brightnessctl read", t.count("brightnessctl -m -l") === 1, t.log);
            }], [() => !Brightness.active, () => {
                t.check("the service is let go once the popup is gone", !Brightness.active, "refs " + Brightness.refCount);
            }], [() => t.logged("brightnessctl -q -d fake set") >= 1, () => {
                t.check("the first key set the value", t.logged("brightnessctl -q -d fake set 450") === 1, t.log);
            }],
            // step-exempt: 11.5 s of quiet is what is checked: the old timer would have read twice by now
            [11500, () => {
                readLog();
                t.check("no process reads the brightness while nobody asked", t.count("brightnessctl -m -l") === 1 && t.count("ddcutil") <= 1, t.log);
                t.setRaw(300);
            }], [() => !writer.running, () => {
                events.brightness(1);
            }], [() => t.cards.length >= 2, () => {
                t.check("a key after the pause shows the value of now, not the old one", t.cards.length === 2 && t.cards[1] === "35%", JSON.stringify(t.cards));
                readLog();
                t.check("it was a file read, not a process", t.count("brightnessctl -m -l") === 1, t.log);
            }], [() => !Brightness.active, () => {
                t.check("let go again after the second popup", !Brightness.active);
                // The bar's own use: the value follows the file every 5 s, still without a process.
                bar.active = true;
                t.setRaw(800);
            }], [() => Brightness.percent("backlight:fake") === 80, () => {
                t.check("the bar sees the change in the file", Brightness.percent("backlight:fake") === 80, Brightness.percent("backlight:fake"));
                readLog();
                t.check("the bar's reading started no process", t.count("brightnessctl -m -l") === 1, t.log);
                bar.active = false;
            }], [() => !Brightness.active, () => {
                t.check("the bar letting go stops the service", !Brightness.active);
                // The keyboard light: one level a press (1 of 2 → 2), never the default device.
                events.keyboardLight(1);
            }], [() => t.logged("brightnessctl -q -d fake::kbd_backlight set") >= 1 && t.cards.length >= 3, () => {
                readLog();
                t.check("the keyboard light went one level up", t.count("brightnessctl -q -d fake::kbd_backlight set 2") === 1, t.log);
                t.check("its card says how bright", t.cards[t.cards.length - 1] === "100%", JSON.stringify(t.cards));
                t.check("the panel stays the default device", Brightness.defaultDevice === "backlight:fake", Brightness.defaultDevice);
            }], [() => !Brightness.active, () => {
                // A monitor plugged in while nothing holds the service (the popup gone): found at the next use.
                t.plugIn(7, "DP-3");
            }], [() => !detectWriter.running, () => {
                Brightness.screensChanged();
                t.check("a screen change while unused marks the devices for a new scan", !Brightness.ready);
                bar.active = true;
            }], [() => Brightness.forScreen("DP-3") === "ddc:i2c-7", () => {
                t.check("the plugged-in monitor is found", Brightness.forScreen("DP-3") === "ddc:i2c-7", JSON.stringify(Brightness.devices));
                // A re-dock while held: the bus and the connector change (DP-3 → DP-10, i2c-7 → i2c-9).
                t.plugIn(9, "DP-10");
            }], [() => !detectWriter.running, () => {
                Brightness.screensChanged();
            }], [() => Brightness.forScreen("DP-10") === "ddc:i2c-9", () => {
                t.check("after the re-dock the monitor is on its new bus", Brightness.forScreen("DP-10") === "ddc:i2c-9", JSON.stringify(Brightness.devices));
                t.check("the gone bus is dropped", Brightness.device("ddc:i2c-7") === null, JSON.stringify(Brightness.devices));
                Brightness.setPercent("ddc:i2c-9", 40);
            }], [() => t.logged("ddcutil --noverify -b 9 setvcp 10 40") >= 1, () => {
                t.check("its brightness can be set", t.logged("ddcutil --noverify -b 9 setvcp 10 40") === 1, t.log);
                bar.active = false;
            }]])
    }
}
