.pragma library

// Physical interfaces only: a WireGuard/Mullvad tunnel rides on wlp/enp and would count twice.
const PHYSICAL = /^\s*(en|wl|eth|ww)\S*:\s*(.*)$/;

// Total received / sent bytes over the physical interfaces in /proc/net/dev.
function totals(text) {
    let rx = 0, tx = 0;
    for (const line of String(text || "").split("\n")) {
        const m = line.match(PHYSICAL);
        if (!m)
            continue;
        const f = m[2].trim().split(/\s+/);
        rx += Number(f[0]) || 0;
        tx += Number(f[8]) || 0;
    }
    return { rx: rx, tx: tx };
}

// Mbit/s between two samples ({ t (ms), rx, tx }); a counter going back (interface reset) gives null.
function rates(last, cur) {
    if (!last || cur.rx < last.rx || cur.tx < last.tx)
        return null;
    const dt = Math.max(0.2, (cur.t - last.t) / 1000);
    return { down: (cur.rx - last.rx) * 8 / 1e6 / dt, up: (cur.tx - last.tx) * 8 / 1e6 / dt };
}

// One line of `nethogs -t` → "refresh" (a new block of rates starts), a process
// { pid, name, up, down } (KB/s), or null (anything else).
function hogsLine(line) {
    if (String(line).startsWith("Refreshing:"))
        return "refresh";
    const f = String(line).split("\t");
    const m = f.length === 3 ? f[0].match(/^(.*)\/(\d+)\/(\d+)$/) : null;
    return m ? { pid: Number(m[2]), name: m[1], up: Number(f[1]) || 0, down: Number(f[2]) || 0 } : null;
}
