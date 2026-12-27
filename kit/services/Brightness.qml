pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "brightness.js" as B

// Laptop backlight and keyboard light (brightnessctl) and monitors over DDC/CI (ddcutil).
// A backlight's current value is read from sysfs (a file read, no process); brightnessctl runs
// only to find the devices and to write. The kernel does not tell inotify when the value changes,
// so the read happens when asked (read()) and, while something holds the service, every 5 s.
// DDC is slow (0.1–0.5 s a call): commands run one at a time, a value waiting to be sent is
// replaced by a newer one, and writes skip the read-back (--noverify). Device ids keep the
// form ("ddc:i2c-10", "backlight:intel_backlight").
// The devices are found again (rescan) when a monitor comes or goes (2 s after the last change:
// `ddcutil detect` is slow) and when the service comes back after RESCAN_AFTER unused: a re-dock
// renumbers the DDC buses and renames MST connectors (DP-6 becomes DP-10). A device whose bus is
// gone is dropped. While a scan runs, `ready` is false.
RefCounted {
    id: root

    property string sysfsRoot: "/sys/class"     // the tests point it at a folder of their own
    property var devices: []
    property var values: ({})     // id -> percent, -1 = not read yet
    property bool ready: false
    readonly property int rescanAfterMs: 300000
    property double pausedAt: 0
    readonly property bool available: devices.length > 0
    readonly property string defaultDevice: B.defaultDevice(devices, ServiceSettings.lastBrightnessDevice)

    function device(id) {
        return devices.find(d => d.id === id) ?? null;
    }
    function percent(id) {
        return values[id] ?? -1;
    }
    // The monitor on that screen (DDC connector = Hyprland output name), else the default.
    function forScreen(screenName) {
        const d = devices.find(x => x.class === "ddc" && x.connector === screenName);
        return d ? d.id : defaultDevice;
    }
    function iconName(id) {
        return B.iconName(device(id), percent(id));
    }

    // The device set last (a slider, not a group) is the default after a restart.
    function setPercent(id, pct) {
        if (device(id))
            ServiceSettings.remember("lastBrightnessDevice", id);
        apply(id, pct);
    }
    function apply(id, pct) {
        const d = device(id);
        if (!d)
            return;
        const raw = B.rawFor(d, pct);
        const v = Object.assign({}, values);
        v[id] = Math.round(raw / (d.max > 0 ? d.max : 100) * 100);
        values = v;
        if (d.class === "ddc")
            enqueue("set:" + d.bus, ["ddcutil", "--noverify", "-b", String(d.bus), "setvcp", "10", String(raw)]);
        else
            enqueue("set:" + d.id, ["brightnessctl", "-q", "-d", d.name, "set", String(raw)]);
    }
    // Reads one device again (it may have been changed elsewhere); `updated` follows.
    signal updated
    function read(id) {
        const d = device(id);
        if (d?.class === "ddc")
            enqueue("get:" + d.bus, ["ddcutil", "-b", String(d.bus), "getvcp", "10", "--terse"]);
        else
            readBacklights(true);
    }
    // Backlights and keyboard lights: one small file each, no process. `updated` follows.
    property bool asked: false
    function readBacklights(ask) {
        asked = !!ask;
        for (let i = 0; i < sysfs.count; i++)
            sysfs.objectAt(i)?.reload();
        asked = false;
    }

    function rescan() {
        ready = false;
        enqueue("list", ["brightnessctl", "-m", "-l"]);
        enqueue("detect", ["ddcutil", "detect", "--terse"]);
    }

    // ---- one command at a time; a queued command with the same key is replaced ----
    property var queue: []
    function enqueue(key, cmd) {
        const q = queue.filter(e => e.key !== key);
        q.push({ key: key, cmd: cmd });
        queue = q;
        if (!runner.running && runner.ends === 0)
            next();
    }
    function next() {
        if (runner.running || !queue.length)
            return;
        const e = queue[0];
        queue = queue.slice(1);
        runner.key = e.key;
        runner.command = e.cmd;
        runner.running = true;
    }
    function received(key, text) {
        if (key === "list") {
            const back = B.parseBrightnessctl(text);
            merge(back, d => d.class !== "ddc");
            const v = Object.assign({}, values);
            for (const d of back)
                v[d.id] = B.percent(d);
            values = v;
        } else if (key === "detect") {
            const ddc = B.parseDdcDetect(text);
            merge(ddc, d => d.class === "ddc");
            for (const d of ddc)
                enqueue("get:" + d.bus, ["ddcutil", "-b", String(d.bus), "getvcp", "10", "--terse"]);
            ready = true;
            updated();
        } else if (key.startsWith("get:")) {
            const r = B.parseVcp(text);
            const id = "ddc:i2c-" + key.slice(4);
            if (r) {
                devices = devices.map(d => d.id === id ? Object.assign({}, d, { max: r.max, value: r.value }) : d);
                const v = Object.assign({}, values);
                v[id] = B.percent({ value: r.value, max: r.max });
                values = v;
            }
        }
        if (key === "list" || key.startsWith("get:"))
            updated();
    }
    // Replaces the devices of one kind, keeping known values.
    function merge(found, ofKind) {
        const keep = devices.filter(d => !ofKind(d));
        devices = keep.concat(found.map(f => Object.assign({}, devices.find(d => d.id === f.id) ?? {}, f)));
    }

    // The output can arrive after the exit: the next command starts only once both are in,
    // else one monitor's answer is filed under the next one's.
    Process {
        id: runner
        property string key: ""
        property int ends: 0
        function end() {
            if (++ends < 2)
                return;
            ends = 0;
            root.received(key, out.text);
            Qt.callLater(root.next);
        }
        stdout: StdioCollector {
            id: out
            onStreamFinished: runner.end()
        }
        onExited: runner.end()
    }

    onActiveChanged: {
        if (!active)
            pausedAt = Date.now();
        else if (!ready || Date.now() - pausedAt > rescanAfterMs)
            rescan();
    }
    // A monitor came or went: found again 2 s after the last change, or at the next use.
    function screensChanged() {
        if (active)
            settle.restart();
        else
            ready = false;
    }
    Connections {
        target: Quickshell
        function onScreensChanged() {
            root.screensChanged();
        }
    }
    Timer {
        id: settle
        interval: 2000
        onTriggered: root.rescan()
    }

    // The current value of each backlight and keyboard light (the file brightnessctl itself shows
    // as the real value). The maximum does not change: it stays from the scan.
    Instantiator {
        id: sysfs
        model: root.devices.filter(d => d.class !== "ddc")
        delegate: FileView {
            required property var modelData
            path: root.sysfsRoot + "/" + (modelData.class === "leds" ? "leds" : "backlight") + "/" + modelData.name
                + (modelData.class === "leds" ? "/brightness" : "/actual_brightness")
            blockLoading: true
            printErrors: false
            onLoaded: {
                const raw = Number(text().trim());
                if (isNaN(raw))
                    return;
                const pct = B.percent({ value: raw, max: modelData.max });
                const changed = root.values[modelData.id] !== pct;
                if (changed) {
                    const v = Object.assign({}, root.values);
                    v[modelData.id] = pct;
                    root.values = v;
                }
                // A read someone asked for is answered even when the value is the same.
                if (changed || root.asked) {
                    root.updated();
                }
            }
        }
    }

    // Backlights are a file read (no process); monitors only every few minutes (their own buttons).
    Timer {
        interval: 5000
        running: root.active && sysfs.count > 0
        repeat: true
        onTriggered: root.readBacklights()
    }
    Timer {
        interval: 300000
        running: root.active && root.ready
        repeat: true
        onTriggered: {
            for (const d of root.devices)
                if (d.class === "ddc")
                    root.enqueue("get:" + d.bus, ["ddcutil", "-b", String(d.bus), "getvcp", "10", "--terse"]);
        }
    }
}
