import QtQuick
import "../../kit/services"
import "../../kit/bar"
import "../../kit/bar/units.js" as Units

// drift · Performance Monitor's app list (the popout's content): the top apps for the load's tab
// (CPU share, GPU load and VRAM from the Procs service's "gpu" module, or memory), named by Procs.
// Host-free; the host sets `active` while its popout shows.
ProcList {
    id: root

    property Load load: null
    property bool active: false
    readonly property string tab: load?.tab ?? "cpu"

    function gb(kb) {
        return Units.bytes(kb * 1024);
    }

    // Up to five, however idle; a tab with fewer is shorter.
    settleMs: 5000
    view: tab
    // GPU: load, then VRAM in its own column (as in the bar).
    columns: tab === "gpu" ? ["100%", "00 GB"] : tab === "ram" ? ["00 GB"] : ["00.0%"]
    rows: {
        if (!active)
            return [];
        if (tab === "gpu") {
            return LoadApps.apps("gpu", 5).map(g => ({
                        name: g.name,
                        icon: g.icon,
                        values: [Units.percent(g.sm), Units.bytes(g.fb * 1048576)],
                        fraction: g.sm / 100
                    }));
        }
        if (tab === "ram") {
            const total = SystemLoad.totalMemoryMB * 1024 || 1;
            return LoadApps.apps("ram", 5).map(g => ({
                        name: g.name,
                        icon: g.icon,
                        values: [gb(g.memKB)],
                        fraction: g.memKB / total
                    }));
        }
        if (measuring)
            return [];
        // Each process's share of the whole CPU, the same scale as the bar.
        return LoadApps.apps("cpu", 5).map(g => ({
                    name: g.name,
                    icon: g.icon,
                    values: [Units.percent(g.cpu)],
                    fraction: g.cpu / 100
                }));
    }
    measuring: !LoadApps.measured(tab)
    emptyText: measuring ? "Measuring…" : "No app is busy right now"
    emptyIcon: measuring ? "hourglass_empty" : "speed"

    ServiceRef {
        service: Procs
        modules: root.tab === "gpu" ? ["list", "gpu"] : ["list"]
        active: root.active
    }
    // The memory total for the RAM tab's meters.
    ServiceRef {
        service: SystemLoad
        modules: ["memory"]
        active: root.active && root.tab === "ram"
    }
}
