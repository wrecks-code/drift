.pragma library

// Process list from `cat /proc/[0-9]*/stat` plus the first line of /proc/stat, and the pure
// half of turning processes into apps (Procs.qml does the desktop-entry and icon lookups).

const PAGE_KB = 4;

// One /proc/<pid>/stat line → { pid, ppid, name, ticks, memKB }. The name sits in parentheses and
// may hold spaces and ")" itself, so the fields after it start at the last ")".
function statLine(line) {
    const open = line.indexOf("("), close = line.lastIndexOf(")");
    if (open < 0 || close < open)
        return null;
    const f = line.slice(close + 2).split(" ");
    const pid = Number(line.slice(0, open));
    if (!(pid > 0) || f.length < 22)
        return null;
    // After the name: state(0) ppid(1) … utime(11) stime(12) … rss(21), in pages.
    return { pid: pid, ppid: Number(f[1]) || 0, name: line.slice(open + 1, close), ticks: (Number(f[11]) || 0) + (Number(f[12]) || 0), memKB: (Number(f[21]) || 0) * PAGE_KB };
}

// The whole read → { total (jiffies of all CPUs), procs: [..] }.
function parse(text) {
    let total = 0;
    const procs = [];
    for (const line of String(text || "").split("\n")) {
        if (line.startsWith("cpu ")) {
            total = line.slice(4).trim().split(/\s+/).slice(0, 8).reduce((s, v) => s + (Number(v) || 0), 0);
            continue;
        }
        const p = statLine(line);
        if (p)
            procs.push(p);
    }
    return { total: total, procs: procs };
}

// Each process's share of the whole CPU between two reads, in percent (dgop's scale, the same as
// the bar's CPU load). A process new since the last read counts from 0.
function withCpu(last, cur) {
    const dt = last ? cur.total - last.total : 0;
    const before = new Map((last?.procs ?? []).map(p => [p.pid, p.ticks]));
    return cur.procs.map(p => Object.assign({}, p, { cpu: dt > 0 ? Math.max(0, (p.ticks - (before.get(p.pid) ?? p.ticks)) / dt * 100) : 0 }));
}

// "/usr/bin/foo --x", "C:\Games\Bar.exe" → "foo", "Bar".
function clean(raw) {
    const first = String(raw ?? "").split(" --")[0].trim();
    const base = first.split(/[\\/]/).pop() || first;
    return base.replace(/\.exe$/i, "");
}

// items: [{ pid, name, <keys…> }] → the top `count` programs by `score(g)`, keys summed, each
// with the pid and raw name of its biggest process (by the first key) for the app lookup.
function group(items, keys, score, count) {
    const by = new Map();
    for (const it of items) {
        const key = clean(it.name);
        if (!key)
            continue;
        let g = by.get(key);
        if (!g) {
            g = { key: key, pid: it.pid, raw: it.name, best: -1, count: 0 };
            for (const k of keys)
                g[k] = 0;
            by.set(key, g);
        }
        g.count++;
        for (const k of keys)
            g[k] += Number(it[k]) || 0;
        const own = Number(it[keys[0]]) || 0;
        if (own > g.best) {
            g.best = own;
            g.pid = it.pid;
            g.raw = it.name;
        }
    }
    return Array.from(by.values()).sort((a, b) => score(b) - score(a)).slice(0, count);
}

// Named groups (`group`, biggest first) → one per app: programs of one name become one, their values
// added up, the biggest one's pid and icon, `programs` the keys of all. Sorted again by the sums.
function byApp(groups, keys, score) {
    const by = new Map();
    for (const g of groups) {
        const a = by.get(g.name);
        if (!a) {
            by.set(g.name, Object.assign({}, g, { programs: [g.key] }));
            continue;
        }
        for (const k of keys)
            a[k] += g[k];
        a.count += g.count;
        a.icon = a.icon || g.icon;
        a.programs.push(g.key);
    }
    return Array.from(by.values()).sort((a, b) => score(b) - score(a));
}

// Desktop entries by the program their Exec= runs (full path and file name), each noting whether
// it passes a fixed argument ("dms run" is not the plain "dms").
function execIndex(entries, commandOf) {
    const map = {};
    for (const e of entries) {
        const argv = commandOf(e);
        if (!argv[0])
            continue;
        const item = { entry: e, plain: !argv.slice(1).some(a => !String(a).startsWith("%")) };
        for (const key of new Set([argv[0], argv[0].split("/").pop()]))
            (map[key] = map[key] ?? []).push(item);
    }
    return map;
}

// The entry that runs `program` (path or file name): the one without fixed arguments, or the
// only one there is.
function execEntry(index, program) {
    const p = String(program ?? "");
    const items = (p && (index[p] ?? index[p.split("/").pop()])) || [];
    return (items.find(i => i.plain) ?? (items.length === 1 ? items[0] : null))?.entry ?? null;
}

// The kernel cuts a process name to 15 characters: then the whole one from the program it runs
// ("SomeCardTracker", "S:\\Games\\SomeCardTrackerPlus.exe" → "SomeCardTrackerPlus").
function fullName(raw, paths) {
    const name = String(raw ?? "");
    if (name.length === 15)
        for (const path of paths ?? []) {
            const base = String(path).split(" --")[0].split(/[\\/]/).pop();
            if (base.startsWith(name))
                return clean(base);
        }
    return clean(name);
}

// A name without what programs and desktop entries write differently: case, spaces, "-" and "_".
function plain(name) {
    return String(name ?? "").toLowerCase().replace(/[\s_-]+/g, "");
}

// Desktop entries by their id (whole, and what follows each dot) and by their name, as plain().
function nameIndex(entries) {
    const ids = new Map(), names = new Map();
    const add = (map, key, e) => {
        if (key.length >= 3 && !map.has(key))
            map.set(key, e);
    };
    for (const e of entries) {
        const parts = String(e?.id ?? "").split(".");
        for (let i = 0; i < parts.length; i++)
            add(ids, plain(parts.slice(i).join(".")), e);
        add(names, plain(e?.name), e);
    }
    return { ids: ids, names: names };
}

// The entry a program name stands for when no Exec runs it: a Flatpak's id ends in it
// ("editor" → org.example.editor), or a Wine program carries the entry's name or id
// ("Some.Store.exe" → Some.Store, "SomeTool.exe" → some-tool).
function namedEntry(index, name) {
    const n = plain(name);
    return index.ids.get(n) ?? index.names.get(n) ?? null;
}

// `nvidia-smi pmon -s um -c 1` → [{ pid, name, sm (GPU load %), fb (VRAM MB) }]. The columns come
// from the header ("# gpu pid type sm mem … fb … command"), by name: driver branches print more or
// fewer of them (jpg, ofa, ccpm). The command is the last column and may hold spaces. Idle lines
// ("-" for the pid) and lines before a header are skipped.
function pmon(text) {
    const out = [];
    let cols = null;
    for (const line of String(text || "").split("\n")) {
        if (line.startsWith("#")) {
            const names = line.slice(1).trim().split(/\s+/);
            if (names.includes("pid"))
                cols = names;
            continue;
        }
        if (!cols)
            continue;
        const f = line.trim().split(/\s+/);
        const last = cols.length - 1;
        if (f.length < cols.length)
            continue;
        const at = name => cols.indexOf(name);
        const pid = Number(f[at("pid")]);
        if (!(pid > 0))
            continue;
        const num = name => at(name) >= 0 && at(name) < last ? Number(f[at(name)]) || 0 : 0;
        out.push({ pid: pid, name: f.slice(last).join(" "), sm: num("sm"), fb: num("fb") });
    }
    return out;
}
