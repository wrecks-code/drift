.pragma library
.import "units.js" as Units
.import "../qs/settings.js" as DS

// One lsblk call gives every mounted filesystem with size, used and free bytes (statvfs, like df).
const LSBLK = ["lsblk", "--json", "--list", "--bytes", "-o", "PATH,PKNAME,TYPE,ROTA,MODEL,TRAN,FSTYPE,LABEL,UUID,MOUNTPOINTS,FSSIZE,FSUSED,FSAVAIL"];

function parse(text) {
    let devs;
    try {
        devs = JSON.parse(text).blockdevices || [];
    } catch (e) {
        return null;
    }
    const byName = {};
    for (const d of devs)
        byName[d.path.replace("/dev/", "")] = d;
    const out = [];
    for (const d of devs) {
        const mounts = (d.mountpoints || []).filter(m => m && m.startsWith("/"));
        if (!mounts.length || !d.fssize || d.type === "loop" || d.type === "rom")
            continue;
        // btrfs subvolumes share one device: name it after / if it holds it, else the shortest path.
        const mount = mounts.includes("/") ? "/" : mounts.slice().sort((a, b) => a.length - b.length)[0];
        let disk = d;
        while (disk.pkname && byName[disk.pkname])
            disk = byName[disk.pkname];
        const used = Number(d.fsused) || 0, avail = Number(d.fsavail) || 0;
        out.push({
            id: d.uuid || d.path,
            mount: mount,
            fstype: d.fstype || "",
            label: d.label || "",
            model: (disk.model || "").trim(),
            kind: (disk.tran === "usb" || d.tran === "usb") ? "usb" : (disk.rota || d.rota) ? "hdd" : "ssd",
            size: Number(d.fssize),
            used: used,
            avail: avail,
            // Same as df: reserved blocks count as neither used nor free.
            fraction: used + avail > 0 ? used / (used + avail) : 0
        });
    }
    return out;
}

function defaultName(d) {
    if (d.mount === "/")
        return "System";
    if (d.label)
        return d.label;
    return (d.mount || "").split("/").pop() || d.mount || "Drive";
}

// Boot/EFI partitions and anything tiny: out of the bar unless picked, and out of the list while off.
function isBoot(d) {
    return (d.mount || "").startsWith("/boot") || d.mount === "/efi" || d.fstype === "vfat" || d.size < 8e9;
}

// Quick Settings' drives (drift · Quick Settings): what can be picked, system first.
function selectable(found) {
    return merge(found, []).filter(d => d.mount === "/" || !isBoot(d));
}

// The stored pick is an array of ids (JSON text before); an empty one (the default)
// means the system drive only. No drive at all is Quick Settings' showDrives off.
function chosenIds(found, setting) {
    const ids = DS.list(setting);
    return ids.length > 0 ? ids : found.filter(d => d.mount === "/").map(d => d.id);
}

function chosen(found, setting) {
    const ids = chosenIds(found, setting);
    return selectable(found).filter(d => ids.indexOf(d.id) !== -1);
}

// The setting after one drive's switch; ids of unplugged drives stay.
function choose(found, setting, id, on) {
    const ids = chosenIds(found, setting).filter(x => x !== id);
    return on ? ids.concat(id) : ids;
}

// Four named drives don't fit next to Performance Monitor in one bar section, so only the system
// drive shows always, the rest when they fill up.
function defaultShow(d) {
    return isBoot(d) ? "off" : d.mount === "/" ? "always" : "full";
}

// Disk Space's stored drives: an array of { id, show, … } (JSON text before).
function readConfig(s) {
    return DS.list(s).filter(c => c && c.id);
}

// Saved order first (also drives that aren't mounted right now), newly seen drives after it.
function merge(found, cfg) {
    const byId = {};
    for (const d of found)
        byId[d.id] = d;
    const out = [], seen = {};
    for (const c of cfg) {
        if (seen[c.id])
            continue;
        seen[c.id] = true;
        const d = byId[c.id];
        const base = d || { id: c.id, mount: c.mount || "", fstype: c.fstype || "", label: c.label || "", model: c.model || "", kind: c.kind || "ssd", size: c.size || 0, used: 0, avail: 0, fraction: 0 };
        out.push(Object.assign({}, base, { mounted: !!d, name: c.name || "", show: c.show || defaultShow(base) }));
    }
    // New ones: system first, hidden-by-default last, the rest by mount path.
    const rank = d => d.mount === "/" ? 0 : defaultShow(d) === "off" ? 2 : 1;
    const fresh = found.filter(d => !seen[d.id]).sort((a, b) => rank(a) - rank(b) || a.mount.localeCompare(b.mount));
    for (const d of fresh)
        out.push(Object.assign({}, d, { mounted: true, name: "", show: defaultShow(d) }));
    for (const o of out)
        o.title = o.name || defaultName(o);
    return out;
}

// What the settings page stores: enough to list a drive while it is unplugged.
function toConfig(list) {
    return list.map(d => ({ id: d.id, name: d.name || "", show: d.show, mount: d.mount, label: d.label, model: d.model, kind: d.kind, fstype: d.fstype, size: d.size }));
}

// Decimal units, like the drive's box and the file manager: "206G", "1.7T".
function short(bytes) {
    return Units.short(bytes);
}

// "1.2 TB free of 2.0 TB"; a drive that is not mounted has only its size, or nothing.
function room(d) {
    return d.mounted !== false ? long(d.avail) + " free of " + long(d.size) : d.size ? long(d.size) : "";
}

function long(bytes) {
    return Units.bytes(bytes);
}
