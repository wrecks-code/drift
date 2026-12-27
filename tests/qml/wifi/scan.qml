import QtQuick
import Quickshell
import "kit/services"

// Headless test: the Network service's Wi-Fi scanning (kit/services/WifiScan.qml) against
// stand-in adapters, no NetworkManager: the scanner stays on while a list is open, on the adapter
// there is now, also one that shows up later, and after Wi-Fi was switched on again; each start
// scans once at once; "Scan" scans and says so while it runs. `drift test wifiprompt` runs it.
ShellRoot {
    Item {
        id: t

        // The scans nmcli would have run (the adapter's name each).
        property var scans: []

        TestRun {
            id: run
        }
        function check(name, ok, info) {
            run.check(name, ok, info);
        }

        component Adapter: QtObject {
            property string name
            property bool scannerEnabled: false
        }
        Adapter {
            id: first
            name: "wlan0"
        }
        Adapter {
            id: second
            name: "wlan1"
        }

        WifiScan {
            id: scanner
            wifiEnabled: true
            // Stands in for nmcli: a scan that takes 300 ms ("fail" in the name: one that fails).
            command: dev => {
                t.scans = t.scans.concat([dev]);
                return ["sh", "-c", "sleep 0.3; [ \"$0\" != fail ]", dev];
            }
        }

        // Each step waits for the scan before it to end (300 ms each, longer under load), not a fixed time.
        readonly property var idle: () => !scanner.scanning
        Component.onCompleted: run.steps([() => {
                t.check("nothing without a list open", t.scans.length === 0 && !scanner.wanted);
                scanner.users = 1;
                t.check("a list opens before the adapter is there: no scan yet", t.scans.length === 0);
                scanner.device = first;
                t.check("the adapter shows up: scanner on, one scan at once", first.scannerEnabled && JSON.stringify(t.scans) === JSON.stringify(["wlan0"]), JSON.stringify(t.scans));
                t.check("scanning while it runs", scanner.scanning);
                t.check("no second scan while one runs", !scanner.scan() && t.scans.length === 1);
            }, [idle, () => {
                t.check("the scan ended", !scanner.scanning && !scanner.failed);
                t.check("Scan scans again", scanner.scan() && scanner.scanning && t.scans.length === 2);
            }], [idle, () => {
                scanner.wifiEnabled = false;
                t.check("Wi-Fi off: scanner off, no scan", !first.scannerEnabled && !scanner.scan() && t.scans.length === 2);
                scanner.wifiEnabled = true;
                t.check("Wi-Fi on again while open: scanner on, scans at once", first.scannerEnabled && t.scans.length === 3 && scanner.scanning, t.scans.length);
            }], [idle, () => {
                scanner.device = second;
                t.check("another adapter: the old one's scanner off, the new one's on", !first.scannerEnabled && second.scannerEnabled && t.scans[3] === "wlan1", JSON.stringify(t.scans));
            }], [idle, () => {
                scanner.device = null;
                t.check("the adapter goes: nothing left on", !second.scannerEnabled && !scanner.scan());
                second.name = "fail";
                scanner.device = second;
            }], [idle, () => {
                t.check("a scan nmcli refused is marked", scanner.failed);
                scanner.users = 0;
                t.check("the list closes: scanner off, no scan", !second.scannerEnabled && t.scans.length === 5, t.scans.length);
            }]])
    }
}
