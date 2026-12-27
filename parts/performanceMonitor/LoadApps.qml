pragma Singleton
import QtQuick
import "../../kit/services"
import "topapp.js" as T

// drift · Performance Monitor's apps: the processes of a group ("cpu", "gpu", "ram") by app, for the
// popout's list, and the top app of each group for the pill's icons. Referenced per group
// (`modules`), and only then are processes read: once for all bars, however many monitors.
RefCounted {
    id: root

    moduleRefs: ({ cpu: 0, gpu: 0, ram: 0 })

    readonly property var keys: ({ cpu: ["cpu"], gpu: ["sm", "fb"], ram: ["memKB"] })
    // The GPU's by load, then VRAM.
    function score(kind, g) {
        return kind === "gpu" ? g.sm * 1e6 + g.fb : g[keys[kind][0]];
    }
    function items(kind) {
        return kind === "gpu" ? Procs.gpuProcs : Procs.procs;
    }

    // The biggest first, with name and icon.
    function apps(kind, count) {
        return Procs.group(items(kind), keys[kind], g => score(kind, g), count);
    }
    // A CPU share needs two reads.
    function measured(kind) {
        return kind === "gpu" ? Procs.gpuSamples > 0 : Procs.samples > (kind === "ram" ? 0 : 1);
    }

    readonly property var top: ({ cpu: cpuTop, gpu: gpuTop, ram: ramTop })

    component Top: QtObject {
        id: top
        required property string kind
        readonly property bool wanted: root.moduleRefs[kind] > 0
        // { key, pid, raw, behind } (topapp.js). It stays when the last reference goes, so the icon
        // does not leave before its group has.
        property var pick: null
        readonly property var live: pick ? Procs.app(pick.pid, pick.raw) : null
        // What the pill shows: { key, name, icon }. The one before stays until the programs of a new
        // one are read, and an icon stays after its process ended.
        property var app: null
        onLiveChanged: {
            if (!pick)
                app = null;
            else if (wanted && live.known && (live.icon !== "" || app?.key !== pick.key || app.icon === ""))
                app = { key: pick.key, name: live.name, icon: live.icon };
        }

        function sample() {
            if (!wanted || !root.measured(kind))
                return;
            const busy = root.items(kind).filter(p => root.score(kind, p) > 0);
            const next = T.step(pick, Procs.group(busy, root.keys[kind], g => root.score(kind, g), 1, 0.1)[0] ?? null);
            if (next !== pick)
                pick = next;
        }
        onWantedChanged: if (wanted) {
            pick = null;
            sample();
        }
    }
    Top {
        id: cpuTop
        kind: "cpu"
    }
    Top {
        id: gpuTop
        kind: "gpu"
    }
    Top {
        id: ramTop
        kind: "ram"
    }

    Connections {
        target: Procs
        enabled: root.active
        function onSamplesChanged() {
            cpuTop.sample();
            ramTop.sample();
        }
        function onGpuSamplesChanged() {
            gpuTop.sample();
        }
    }
    // The GPU's processes need the list too, for their names and parents.
    ServiceRef {
        service: Procs
        modules: gpuTop.wanted ? ["list", "gpu"] : ["list"]
        active: root.active
    }
}
