pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "sysload.js" as S

// CPU load and temperature, memory, and (NVIDIA) GPU load, VRAM and temperature. Each part runs
// only while referenced: `ServiceRef { service: SystemLoad; modules: ["cpu", "gpu"] }`.
// CPU and memory are read from /proc every 2 s; the GPU comes from one long-running nvidia-smi
// that reports every 2 s, not one process per tick (a Watch: back if it ends).
// A temperature without a sensor is NaN (shown as nothing, never "0°"); the GPU fields hold only
// while `gpuAvailable`: without NVIDIA it stays false, and when nvidia-smi stops or goes quiet the
// values are cleared rather than left frozen.
RefCounted {
    id: root

    moduleRefs: ({ cpu: 0, memory: 0, gpu: 0 })
    defaultModules: ["cpu", "memory", "gpu"]
    readonly property bool cpuOn: moduleRefs.cpu > 0
    readonly property bool memoryOn: moduleRefs.memory > 0
    readonly property bool gpuOn: moduleRefs.gpu > 0

    property real cpuPercent: 0          // percent
    property real cpuCelsius: NaN  // °C, NaN = no sensor (yet)
    property real memoryPercent: 0       // percent
    property real usedMemoryMB: 0
    property real totalMemoryMB: 0
    property real gpuPercent: 0           // percent
    property real gpuCelsius: NaN  // °C, NaN = none
    property real vramUsedMB: 0
    property real vramTotalMB: 0
    property bool gpuAvailable: false

    property var lastCpu: null
    property string cpuTempPath: ""

    FileView {
        id: stat
        path: "/proc/stat"
        blockLoading: true
        printErrors: false
        onLoaded: {
            if (!root.cpuOn)
                return;
            const cur = S.cpuTimes(text());
            const u = S.cpuUsage(root.lastCpu, cur);
            if (u !== null)
                root.cpuPercent = u;
            root.lastCpu = cur;
        }
    }
    FileView {
        id: meminfo
        path: "/proc/meminfo"
        blockLoading: true
        printErrors: false
        onLoaded: {
            const m = S.memory(text());
            if (m) {
                root.memoryPercent = m.percent;
                root.usedMemoryMB = m.usedMB;
                root.totalMemoryMB = m.totalMB;
            }
        }
    }
    FileView {
        id: cpuTemp
        path: root.cpuTempPath
        blockLoading: true
        printErrors: false
        onLoaded: {
            const t = S.milliToC(text());
            root.cpuCelsius = t === null ? NaN : t;
        }
        onLoadFailed: root.cpuCelsius = NaN
    }
    // Finds the CPU's sensor once: a hwmon chip, else a thermal zone (sysload.js cpuSensor).
    property bool cpuSensorSearched: false
    Process {
        running: root.cpuOn && !root.cpuSensorSearched
        command: ["sh", "-c", "for d in /sys/class/hwmon/hwmon*; do echo \"hwmon $d $(cat $d/name 2>/dev/null)\"; done; for d in /sys/class/thermal/thermal_zone*; do echo \"zone $d $(cat $d/type 2>/dev/null)\"; done"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.cpuSensorSearched = true;
                root.cpuTempPath = S.cpuSensor(text);
            }
        }
    }

    Timer {
        interval: 2000
        running: root.cpuOn || root.memoryOn
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            if (root.cpuOn) {
                stat.reload();
                if (root.cpuTempPath)
                    cpuTemp.reload(); // live-exempt: a hwmon sensor under /sys, which cannot be watched
            }
            if (root.memoryOn)
                meminfo.reload();
        }
    }
    onCpuOnChanged: if (!cpuOn) {
        lastCpu = null;
        cpuCelsius = NaN;
    }

    // Every NVIDIA card by its PCI id ("10de:2786"); the fields above are the first card's.
    property var gpus: ({})
    property string firstGpu: ""
    function gpu(pciId) {
        return gpus[pciId] ?? gpus[firstGpu] ?? null;
    }

    // Back to "no GPU": nothing of the last reading stays on show.
    function clearGpu() {
        gpuAvailable = false;
        gpuPercent = 0;
        gpuCelsius = NaN;
        vramUsedMB = 0;
        vramTotalMB = 0;
        gpus = {};
        firstGpu = "";
    }
    onGpuOnChanged: if (!gpuOn)
        clearGpu()

    // nvidia-smi reports every 2 s: three missed reports and the values are gone (a hung driver).
    Timer {
        id: gpuQuiet
        interval: 6000
        running: root.gpuAvailable
        onTriggered: root.clearGpu()
    }

    // Back if it ends (a driver reload); off for good where there is no NVIDIA card (Watch.gaveUp).
    // While it is down the values are cleared; its next report brings them back.
    Connections {
        target: gpuWatch
        function onRunningChanged() {
            if (!gpuWatch.running)
                root.clearGpu();
        }
    }
    Watch {
        id: gpuWatch
        wanted: root.gpuOn
        command: ["nvidia-smi", "--query-gpu=utilization.gpu,memory.used,memory.total,temperature.gpu,pci.device_id,name", "--format=csv,noheader,nounits", "-lms", "2000"]
        stdout: SplitParser {
            onRead: data => {
                const g = S.nvidia(data);
                if (!g)
                    return;
                if (!root.firstGpu)
                    root.firstGpu = g.pciId;
                const all = Object.assign({}, root.gpus);
                all[g.pciId] = g;
                root.gpus = all;
                if (g.pciId !== root.firstGpu)
                    return;
                root.gpuAvailable = true;
                gpuQuiet.restart();
                if (g.load !== null)
                    root.gpuPercent = g.load;
                root.gpuCelsius = g.temp === null ? NaN : g.temp;
                if (g.vramUsedMB !== null && g.vramTotalMB !== null) {
                    root.vramUsedMB = g.vramUsedMB;
                    root.vramTotalMB = g.vramTotalMB;
                }
            }
        }
    }
}
