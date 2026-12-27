pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import Qt.labs.folderlistmodel
import "../qs"
import "../qs/settings.js" as DS
import "../qs/notify.js" as Notify
import "peripherals.js" as D
import "device-defaults.js" as DeviceD

// Batteries of the devices around the computer (peripherals.js): everything UPower lists but the
// computer's own, and a controller only its dongle knows (drift-controller-battery, which runs
// while such a dongle is plugged in and never on another machine). Nothing is polled here.
// Module "alerts" (Device Batteries on the bar): one notification when a device runs low.
RefCounted {
    id: root

    moduleRefs: ({ alerts: 0 })

    readonly property var conf: DS.read(DriftSettings.store("driftDeviceBatteries"), DeviceD.defaults)
    readonly property int lowPercent: conf.lowPercent

    // A test's list in place of the machine's; null: the machine's.
    property var fake: null
    readonly property var devices: fake ?? D.sorted(upower.concat(controller ? [controller] : []))

    // ---- UPower ----

    property var words: ({})
    readonly property var sources: active ? UPower.devices.values.filter(d => !d.isLaptopBattery && !d.powerSupply && D.kindOf(UPowerDeviceType.toString(d.type)) !== "") : []
    readonly property var upower: sources.filter(d => d.isPresent && d.ready).map(d => ({
                id: d.nativePath,
                name: d.model || UPowerDeviceType.toString(d.type),
                kind: D.kindOf(UPowerDeviceType.toString(d.type)),
                level: Math.round(d.percentage * 100),
                word: words[d.nativePath] ?? "",
                charging: d.state === UPowerDeviceState.Charging
            }))
    // Quickshell does not hand on BatteryLevel (peripherals.js wordsFrom): asked when a device comes
    // or its made-up percentage steps.
    readonly property string wordsFor: sources.map(d => d.nativePath + " " + Math.round(d.percentage * 100)).join("\n")
    onWordsForChanged: if (wordsFor !== "")
        wordsLater.restart()
    Timer {
        id: wordsLater
        interval: 200
        onTriggered: wordsRead.running = true
    }
    Process {
        id: wordsRead
        command: ["sh", "-c", "u=org.freedesktop.UPower; busctl --system call $u /org/freedesktop/UPower $u EnumerateDevices 2>/dev/null | tr ' ' '\\n' | tr -d '\"' | grep '^/' | while read -r p; do busctl --system get-property $u \"$p\" $u.Device NativePath BatteryLevel 2>/dev/null | sed 's/^s \"\\(.*\\)\"$/\\1/; s/^u //' | paste -s; done"]
        stdout: StdioCollector {
            onStreamFinished: root.words = D.wordsFrom(text)
        }
    }

    // ---- a controller behind its own dongle ----

    property var controller: null
    FolderListModel {
        id: dongle
        folder: root.active ? "file:///dev/input/by-id" : ""
        nameFilters: ["usb-ASUSTeK_ROG_RAIKIRI_II*-hidraw"]
        showDirs: false
        showHidden: true
    }
    Watch {
        command: [Paths.tool("drift-controller-battery")]
        wanted: root.active && dongle.count > 0
        onWantedChanged: if (!wanted)
            root.controller = null
        stdout: SplitParser {
            onRead: line => root.controller = D.controllerFrom(line, "ROG Raikiri II")
        }
        onExited: root.controller = null
    }

    // ---- running low ----

    // Not merely switched off: with the warning off the levels already crossed are remembered, so
    // switching it on later does not warn about a device that ran low long ago.
    readonly property bool watching: active && moduleRefs.alerts > 0
    property var told: ({})
    // Shows one message ({ summary, body, icon }); the headless test takes it instead.
    property var send: m => Quickshell.execDetached(Notify.args(m))
    function check() {
        if (!watching)
            return;
        const r = D.alertStep(told, devices, lowPercent);
        told = r.told;
        for (const d of conf.lowAlert ? r.send : [])
            send(D.message(d));
    }
    // `active` turns before the module does (RefCounted.addRef): the first devices come too early.
    onWatchingChanged: check()
    onDevicesChanged: check()
    onLowPercentChanged: check()
}
