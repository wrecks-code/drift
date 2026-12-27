import QtQuick
import "../../kit"
import "../../kit/qs"
import "../../kit/services"
import "defaults.js" as D
import "../../kit/bar/units.js" as Units

DriftPage {
    id: page
    store: "driftPerformanceMonitor"
    defaults: D.defaults

    // The NVIDIA cards nvidia-smi reports, while the page can be seen: the GPU rows are there only
    // when it finds one (Intel and AMD graphics have no load to show).
    readonly property var gpus: Object.values(SystemLoad.gpus).filter(g => g.pciId)
    readonly property bool hasGpu: SystemLoad.gpuAvailable
    ServiceRef {
        service: SystemLoad
        modules: ["gpu"]
        active: page.visible && page.Window.visibility !== Window.Hidden
    }

    // One choice per value: always, only from a load on, or not at all. Two keys, `<what>Show`
    // and `<what>Threshold`; a stored load that is no step is a step of its own.
    function choices(what, steps) {
        const now = page.v(what + "Threshold");
        const all = steps.includes(now) ? steps : steps.concat([now]).sort((a, b) => a - b);
        return [{ label: "Always", value: "always" }].concat(all.map(p => ({ label: "Above " + Units.percent(p), value: p })), [{ label: "Off", value: "off" }]);
    }
    function choice(what) {
        const show = page.v(what + "Show");
        return show === "busy" ? page.v(what + "Threshold") : show;
    }
    function choose(what, v) {
        page.setMany(typeof v === "number" ? { [what + "Show"]: "busy", [what + "Threshold"]: v } : { [what + "Show"]: v });
    }

    DriftCard {
        title: "When to show"
        description: "Above: comes once the load stays over it, goes seconds after it drops"
        DriftSelectRow {
            text: "CPU"
            options: page.choices("cpu", [30, 50, 70, 90])
            value: page.choice("cpu")
            onEdited: v => page.choose("cpu", v)
            resets: page.resets
            resetKeys: ["cpuShow", "cpuThreshold"]
        }
        DriftSelectRow {
            visible: page.hasGpu
            text: "GPU"
            options: page.choices("gpu", [30, 50, 70, 90])
            value: page.choice("gpu")
            onEdited: v => page.choose("gpu", v)
            resets: page.resets
            resetKeys: ["gpuShow", "gpuThreshold"]
        }
        DriftSelectRow {
            visible: page.hasGpu && page.v("gpuShow") !== "off"
            text: "Video memory"
            description: "Shows beside the GPU, and brings it along"
            options: page.choices("vram", [50, 70, 80, 90])
            value: page.choice("vram")
            onEdited: v => page.choose("vram", v)
            resets: page.resets
            resetKeys: ["vramShow", "vramThreshold"]
        }
        DriftSelectRow {
            text: "Memory"
            options: page.choices("ram", [60, 70, 80, 90])
            value: page.choice("ram")
            onEdited: v => page.choose("ram", v)
            resets: page.resets
            resetKeys: ["ramShow", "ramThreshold"]
        }
        DriftNote {
            visible: !page.hasGpu
            kind: "info"
            text: "GPU and video memory need an NVIDIA card; none was found"
        }
    }

    DriftCard {
        title: "Look"
        DriftSegments { page: page; key: "labels" }
        DriftToggle { page: page; key: "showTemps"; description: "Muted number after the CPU and GPU load" }
        DriftToggle { page: page; key: "showTopApp"; description: "The app behind most of each load, next to its value" }
        DriftToggle { page: page; key: "dots" }
        DriftSegments {
            page: page
            key: "unit"
            visible: page.v("ramShow") !== "off" || (page.hasGpu && page.v("vramShow") !== "off" && ["value", "ringValue"].includes(page.v("vramStyle")))
            description: "Memory and video memory"
        }
        DriftSelect { page: page; key: "vramStyle"; visible: page.hasGpu && page.v("gpuShow") !== "off" && page.v("vramShow") !== "off" }
    }

    DriftCard {
        title: "Advanced"
        collapsible: true
        expanded: false
        visible: page.hasGpu && page.v("gpuShow") !== "off" && page.v("showTemps") && page.gpus.length > 1
        DriftSelect {
            page: page
            key: "gpuPciId"
            // The first card is the default (""), so a new card in front changes nothing stored.
            options: page.gpus.map((g, i) => ({ label: g.name || g.pciId, value: i === 0 ? "" : g.pciId }))
        }
    }

    DriftCard {
        title: "Related"
        DriftLink { to: "driftDiskSpace" }
        DriftLink { to: "driftNetworkTraffic" }
    }
}
