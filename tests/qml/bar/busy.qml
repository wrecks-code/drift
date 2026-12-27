import QtQuick
import Quickshell
import "parts/performanceMonitor/defaults.js" as LoadD
import "parts/networkTraffic/defaults.js" as NetD
import "parts/diskSpace/defaults.js" as DiskD
import qs
import qs.bar

// Headless test of the widgets that show only while busy: Performance Monitor, Network
// Traffic and Disk Space, each with a popout open while it calms down. The popout stays, the pill
// with it and not empty, and the pill hides once the popout is closed. They sit in a window so the
// pills' rows lay out; `drift test` runs it offscreen, so nothing shows on the desktop.
ShellRoot {
    FloatingWindow {
        id: win

        implicitWidth: 2560
        implicitHeight: 112
        color: "black"

        TestRun {
            id: run
            // Each step waits for its condition; past this it runs anyway, so its checks fail.
            patience: 5000
        }

        Item {
            id: t
            function check(name, ok, info) {
                run.check(name, ok, info);
            }

            anchors.fill: parent

            BarStrip {
                id: strip
                y: 56
                width: 2560
                height: 56
            }
            Component {
                id: menu
                Item {
                    implicitHeight: 100
                }
            }

            // The widgets that show only while busy, at thresholds no machine reaches: the test
            // alone says when they are.
            Slot {
                id: busyLoad
                x: 0
                strip: strip
                slotId: "busyLoad"
                def: ({ url: Qt.resolvedUrl("parts/performanceMonitor/Widget.qml"), store: "", defaults: Object.assign({}, LoadD.defaults, { cpuShow: "busy", gpuShow: "off", ramShow: "busy", cpuThreshold: 1000, ramThreshold: 1000 }), builtin: true })
            }
            Slot {
                id: busyNet
                x: 600
                strip: strip
                slotId: "busyNet"
                def: ({ url: Qt.resolvedUrl("parts/networkTraffic/Widget.qml"), store: "", defaults: Object.assign({}, NetD.defaults, { downThreshold: 1e9, upThreshold: 1e9 }), builtin: true })
            }
            Slot {
                id: busyDisk
                x: 1200
                strip: strip
                slotId: "busyDisk"
                def: ({ url: Qt.resolvedUrl("parts/diskSpace/Widget.qml"), store: "", defaults: DiskD.defaults, builtin: true })
            }
            function setBusy(on) {
                const state = { streak: 0, gap: 0, hotAt: on ? Date.now() + 60000 : 0 };
                const load = busyLoad.pill.loadData, net = busyNet.pill.netData;
                load.nowMs = net.now = Date.now();
                load.dwell = Object.assign({}, load.dwell, { cpu: state });
                net.downDwell = state;
                const drive = { id: "d", mount: "/mnt/d", fstype: "ext4", label: "D", model: "", kind: "ssd", size: 1e12, used: 95e10, avail: 5e10, fraction: 0.95 };
                busyDisk.pill.diskData.found = on ? [drive] : [];
            }
            readonly property var busySlots: [busyLoad, busyNet, busyDisk]

            Component.onCompleted: run.steps([[() => t.busySlots.every(s => !!s.pill), () => {
                    t.setBusy(true);
                }], [() => t.busySlots.every(s => s.reveal === 1), () => {
                    t.check("busy widgets: they show while busy", t.busySlots.every(s => s.shows && s.implicitWidth > 0), t.busySlots.map(s => s.implicitWidth).join());
                    busyLoad.openPopout();
                    t.setBusy(false);
                    t.check("busy widgets: one without a popout goes once it calms down", !busyNet.pill.stays && !busyDisk.pill.stays);
                }], [() => busyNet.implicitWidth === 0 && busyDisk.implicitWidth === 0 && busyLoad.reveal === 1, () => {
                    t.check("performance: calm again, its popout stays and the pill with it, its group still in it", strip.popout?.key === "busyLoad" && !busyLoad.pill.shown && busyLoad.reveal === 1 && busyLoad.pill.groups.join() === "cpu" && busyLoad.pill.natW > 30, [strip.popout?.key, busyLoad.reveal, busyLoad.pill.groups, busyLoad.pill.natW]);
                    strip.closePopout();
                }], [() => busyLoad.implicitWidth === 0, () => {
                    t.check("performance: the popout closed, the pill hides", busyLoad.implicitWidth === 0 && !busyLoad.visible && busyLoad.pill.groups.length === 0, busyLoad.implicitWidth);
                    t.setBusy(true);
                }], [() => t.busySlots.every(s => s.reveal === 1), () => {
                    busyNet.openPopout();
                    t.setBusy(false);
                }], [() => busyLoad.implicitWidth === 0 && busyDisk.implicitWidth === 0 && busyNet.reveal === 1, () => {
                    t.check("network: calm again, its popout stays and the pill with it", strip.popout?.key === "busyNet" && !busyNet.pill.shown && busyNet.reveal === 1 && busyNet.pill.natW > 30, [strip.popout?.key, busyNet.reveal, busyNet.pill.natW]);
                    strip.closePopout();
                }], [() => busyNet.implicitWidth === 0, () => {
                    t.check("network: the popout closed, the pill hides", busyNet.implicitWidth === 0 && !busyNet.visible, busyNet.implicitWidth);
                    t.setBusy(true);
                }], [() => t.busySlots.every(s => s.reveal === 1), () => {
                    // Not its own popout: opening that reads the real drives.
                    busyDisk.togglePopout({ key: "diskMenu", content: menu });
                    t.setBusy(false);
                }], [() => busyLoad.implicitWidth === 0 && busyNet.implicitWidth === 0 && busyDisk.reveal === 1, () => {
                    t.check("disk space: its last drive gone, the popout stays and the pill is not empty", strip.popout?.key === "diskMenu" && busyDisk.reveal === 1 && busyDisk.pill.drives.join() === "d" && busyDisk.pill.natW > 30, [strip.popout?.key, busyDisk.reveal, busyDisk.pill.drives, busyDisk.pill.natW]);
                    strip.closePopout();
                }], [() => busyDisk.implicitWidth === 0, () => {
                    t.check("disk space: the popout closed, the pill hides", busyDisk.implicitWidth === 0 && !busyDisk.visible, busyDisk.implicitWidth);
                }]])
        }
    }
}
