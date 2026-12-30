pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "../qs"
import "procs.js" as P

// Running processes and the apps they belong to, for the popouts that list apps (Network
// Traffic, Performance Monitor, Privacy). Each part runs only while referenced:
// `ServiceRef { service: Procs }` reads every process's CPU time and memory (one `cat`, every
// 2 s), `modules: ["gpu"]` the GPU load and VRAM per process (`nvidia-smi pmon`), apart from any
// system monitor, so a closed popout costs nothing. Apps come from Quickshell's own desktop
// entries and icon theme, no host.
RefCounted {
    id: root

    moduleRefs: ({ list: 0, gpu: 0 })
    defaultModules: ["list"]
    readonly property bool listOn: moduleRefs.list > 0
    readonly property bool gpuOn: moduleRefs.gpu > 0

    property var procs: []     // [{ pid, ppid, name, cpu (% of the whole CPU), memKB }]
    property int samples: 0    // CPU shares need two reads; the first gives 0 for everything
    property var last: null
    property var gpuProcs: []  // [{ pid, name, sm (GPU load %), fb (VRAM MB) }]
    property int gpuSamples: 0

    onListOnChanged: if (!listOn) {
        procs = [];
        last = null;
        samples = 0;
    }
    onGpuOnChanged: if (!gpuOn) {
        gpuProcs = [];
        gpuSamples = 0;
    }

    readonly property var byPid: {
        const m = new Map();
        for (const p of procs)
            m.set(p.pid, p);
        return m;
    }
    readonly property var execs: P.execIndex(DesktopEntries.applications.values, e => EntryLists.command(e))
    readonly property var named: P.nameIndex(DesktopEntries.applications.values)

    Process {
        id: read
        command: ["sh", "-c", "head -n1 /proc/stat; cat /proc/[0-9]*/stat 2>/dev/null"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (!root.listOn)
                    return;
                const cur = P.parse(text);
                root.procs = P.withCpu(root.last, cur);
                root.last = cur;
                root.samples++;
            }
        }
    }

    Timer {
        // Second read soon, so the CPU shares appear without a long "Measuring…".
        interval: root.samples < 2 ? 700 : 2000
        repeat: true
        triggeredOnStart: true
        running: root.listOn
        onTriggered: if (!read.running)
            read.running = true
    }

    Process {
        id: pmon
        command: ["nvidia-smi", "pmon", "-s", "um", "-c", "1"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (!root.gpuOn)
                    return;
                root.gpuProcs = P.pmon(text);
                root.gpuSamples++;
            }
        }
    }
    Timer {
        interval: 2000
        repeat: true
        triggeredOnStart: true
        running: root.gpuOn
        onTriggered: if (!pmon.running)
            pmon.running = true
    }

    // A process → { name, icon }: the desktop entry whose Exec runs its program (ProcPaths reads
    // that once per pid), else the entry named like it. Without an icon of its own it shows its
    // closest parent's (a browser's content processes, a game under its launcher). `known` is false
    // while the programs it goes by are still being read: the icon can still come.
    function app(pid, rawName) {
        const own = byPid.get(Number(pid));
        const name = P.fullName(rawName || own?.name, ProcPaths.paths[pid]);
        let known = !(pid > 0) || ProcPaths.paths[pid] !== undefined;
        const e = entryFor(pid, name);
        let icon = iconOf(e, name);
        let p = byPid.get(own?.ppid);
        for (let depth = 0; !icon && p && p.pid > 1 && depth < 8; depth++) {
            const pe = entryFor(p.pid, P.fullName(p.name, ProcPaths.paths[p.pid]));
            known = known && ProcPaths.paths[p.pid] !== undefined;
            icon = pe ? iconOf(pe, "") : "";
            p = byPid.get(p.ppid);
        }
        return { name: e?.name || name || "Unknown app", icon: icon, known: known || icon !== "" };
    }

    // The top `count` apps by `score`, with name and icon: P.group's programs, those of one app
    // added up. Only the biggest programs are looked up. `share` (0..1) leaves out those under
    // that share of the biggest: a pill that asks for its top app all the time would otherwise read
    // the program of every short-lived process that used a moment of CPU.
    readonly property int lookedUp: 20
    function group(items, keys, score, count, share) {
        const top = P.group(items, keys, score, lookedUp).filter((g, i, all) => score(g) >= score(all[0]) * (share ?? 0));
        for (const g of top) {
            const a = app(g.pid, g.raw);
            g.name = a.name;
            g.icon = a.icon;
            g.known = a.known;
        }
        return P.byApp(top, keys, score).slice(0, count);
    }

    // The program the pid runs (exe, argv[0]) first, then the names it goes by.
    function entryFor(pid, name) {
        let paths = [];
        if (pid > 0) {
            paths = ProcPaths.paths[pid];
            if (paths === undefined)
                ProcPaths.request(Number(pid));
            for (const path of paths ?? []) {
                const e = P.execEntry(execs, path);
                if (e)
                    return e;
            }
        }
        for (const n of [name].concat((paths ?? []).map(P.clean))) {
            const e = n ? P.execEntry(execs, n) ?? DesktopEntries.heuristicLookup(n) ?? P.namedEntry(named, n) : null;
            if (e)
                return e;
        }
        return null;
    }

    function iconOf(entry, name) {
        return themed(entry?.icon) || themed(name) || themed(name.toLowerCase());
    }

    function themed(icon) {
        if (!icon)
            return "";
        return icon.startsWith("/") ? "file://" + icon : IconFiles.path(icon);
    }
}
