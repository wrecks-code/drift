import QtQuick
import Quickshell.Io

// Wi-Fi scanning for the lists that show the networks around (the Network service holds one).
// While `users` > 0 Quickshell's scanner stays on (NetworkManager scans about every 10 s) on the
// adapter there is now: also one that shows up after the list opened, and again after Wi-Fi was
// switched off and on. Each time that starts it scans once right away. scan(): a scan now that
// nmcli waits for (`scanning` meanwhile, `failed` when nmcli said no).
QtObject {
    id: root

    // Quickshell's WifiDevice (scannerEnabled, name), null while there is none.
    property var device: null
    property bool wifiEnabled: false
    property int users: 0
    readonly property bool wanted: users > 0 && wifiEnabled && !!device
    // Set at once (the process starts a moment later), cleared when it ended.
    property bool scanning: false
    property bool failed: false
    // nmcli asks NetworkManager for a scan and returns once it ended (one field: its list is not used).
    property var command: dev => ["nmcli", "-t", "-f", "SSID", "device", "wifi", "list", "--rescan", "yes", "ifname", dev]

    // The device whose scanner this switched on.
    property var held: null

    onWantedChanged: sync()
    onDeviceChanged: sync()
    Component.onCompleted: sync()

    function sync() {
        if (held && held !== device) {
            try {
                held.scannerEnabled = false;
            } catch (e) {
                // Gone with its adapter.
            }
        }
        held = wanted ? device : null;
        if (device)
            device.scannerEnabled = wanted;
        if (wanted)
            scan();
    }
    function scan() {
        if (!device || !wifiEnabled || scanning)
            return false;
        failed = false;
        scanning = true;
        stuck.restart();
        proc.exec(command(String(device.name)));
        return true;
    }
    // nmcli gives up on a scan within seconds; one that never started never says it ended.
    readonly property Timer stuck: Timer {
        interval: 30000
        onTriggered: root.scanning = root.proc.running
    }

    readonly property Process proc: Process {
        onExited: exitCode => {
            root.failed = exitCode !== 0;
            root.scanning = false;
        }
        onRunningChanged: if (!running)
            root.scanning = false
    }
}
