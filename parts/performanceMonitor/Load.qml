import QtQuick
import "../../kit/services"
import "../../kit/bar/dwell.js" as Dwell
import "../../kit/bar/units.js" as Units
import "../../kit/services/sysload.js" as S

// drift · Performance Monitor's data: CPU, GPU, VRAM and RAM from the SystemLoad service, which
// groups show (always, or while busy with dwell and hold), the texts, and the popout's tab.
// Shared by the pill and the app list. `running` (the host: false while a narrow bar drops the
// widget) holds the service. The GPU group and tab exist only while SystemLoad found an NVIDIA
// card; a temperature shows only when a sensor gave one, in the Region & Location unit.
Item {
    id: root

    // DS.read(<stored settings>, defaults.js), done by the host.
    property var conf: ({})
    property bool running: true

    readonly property bool useIcons: conf.labels === "icons"
    // Enabled at all (GPU polling, settings that depend on it).
    readonly property bool showCpu: conf.cpuShow !== "off"
    readonly property bool showGpu: conf.gpuShow !== "off"
    readonly property bool showRam: conf.ramShow !== "off"
    // A GPU to show: on, and nvidia-smi reports one (none on Intel or AMD graphics).
    readonly property bool hasGpu: showGpu && SystemLoad.gpuAvailable

    // "busy": 2 samples above the threshold (one dip between them is fine) to appear, then stays
    // 6 s after the last one above, so a short spike doesn't flash it and a load hovering around
    // the line neither does.
    readonly property int holdMs: 6000
    property real nowMs: Date.now()
    // Dwell and hold per group (kit/bar/dwell.js).
    property var dwell: ({ cpu: null, gpu: null, ram: null, vram: null })
    function tick() {
        const t = Date.now();
        const pct = { cpu: SystemLoad.cpuPercent, gpu: gpuPercent, ram: SystemLoad.memoryPercent };
        const th = { cpu: conf.cpuThreshold, gpu: conf.gpuThreshold, ram: conf.ramThreshold };
        const d = Object.assign({}, dwell);
        for (const k of ["cpu", "gpu", "ram"])
            d[k] = Dwell.step(d[k], pct[k] >= th[k], 2, t, holdMs, 1);
        d.vram = Dwell.step(d.vram, vramFraction * 100 >= conf.vramThreshold, 1, t, vramHoldMs);
        dwell = d;
        nowMs = t;
    }
    Timer {
        interval: 1000
        repeat: true
        running: root.conf.cpuShow === "busy" || root.conf.gpuShow === "busy" || root.conf.ramShow === "busy" || root.conf.vramShow === "busy"
        onTriggered: root.tick()
    }
    function visibleFor(k, m) {
        return m === "always" || (m === "busy" && Dwell.shown(dwell[k], nowMs, holdMs));
    }
    readonly property bool cpuVisible: visibleFor("cpu", conf.cpuShow)
    readonly property bool gpuVisible: hasGpu && (visibleFor("gpu", conf.gpuShow) || (conf.vramShow === "busy" && vramHigh))
    readonly property bool ramVisible: visibleFor("ram", conf.ramShow)
    readonly property bool anyVisible: cpuVisible || gpuVisible || ramVisible
    readonly property var visibleGroups: [cpuVisible ? "cpu" : "", gpuVisible ? "gpu" : "", ramVisible ? "ram" : ""].filter(k => k !== "")

    readonly property int gpuPercent: Math.round(SystemLoad.gpuPercent)
    readonly property real vramUsedMB: SystemLoad.vramUsedMB
    readonly property real vramTotalMB: SystemLoad.vramTotalMB
    readonly property real vramFraction: vramTotalMB > 0 ? vramUsedMB / vramTotalMB : 0

    // VRAM "busy": appears at the threshold, and stays 8 s after it drops (dwell.js, like the
    // others), so loading screens and texture streaming don't make it come and go.
    readonly property int vramHoldMs: 8000
    readonly property bool vramHigh: Dwell.shown(dwell.vram, nowMs, vramHoldMs)
    readonly property bool showVram: hasGpu && vramTotalMB > 0 && (conf.vramShow === "always" || (conf.vramShow === "busy" && vramHigh))

    readonly property string cpuText: Units.percent(SystemLoad.cpuPercent)
    readonly property bool fahrenheit: ServiceSettings.useFahrenheit
    readonly property string cpuTempText: S.degrees(SystemLoad.cpuCelsius, fahrenheit)
    readonly property string gpuLoadText: Units.percent(gpuPercent)
    // The card picked on the settings page, else the first one.
    readonly property string gpuTempText: S.degrees(SystemLoad.gpu(conf.gpuPciId)?.temp ?? SystemLoad.gpuCelsius, fahrenheit)
    readonly property string vramText: conf.unit === "gb" ? Units.short(vramUsedMB * 1048576) : Units.percent(vramFraction * 100)
    readonly property string ramText: conf.unit === "gb" ? Units.short(SystemLoad.usedMemoryMB * 1048576) : Units.percent(SystemLoad.memoryPercent)

    // The popout's tab: the group under the pointer when it opens (`open()`), then the host's.
    property string hoverTab: "cpu"
    property string tab: "cpu"
    // No GPU tab while there is no GPU to show, whatever was hovered before it went.
    readonly property var tabs: ["cpu", "gpu", "ram"].filter(k => k !== "gpu" || hasGpu)
    function open() {
        tab = tabs.includes(hoverTab) ? hoverTab : "cpu";
    }
    onHasGpuChanged: if (!hasGpu && tab === "gpu")
        tab = "cpu"

    // The groups the pill draws (the host: one its popout holds too): only these have their
    // processes read for the top app's icon, and only with `showTopApp` on.
    property var pillGroups: visibleGroups
    readonly property var topGroups: conf.showTopApp === true && running ? pillGroups : []

    ServiceRef {
        service: LoadApps
        modules: root.topGroups
        active: root.topGroups.length > 0
    }

    ServiceRef {
        service: SystemLoad
        modules: ["cpu", "memory", "gpu"].filter(m => m === "cpu" ? root.showCpu : m === "gpu" ? root.showGpu : root.showRam)
        active: root.running
    }
}
