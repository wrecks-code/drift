.pragma library

// First line of /proc/stat → { idle, total } jiffies.
function cpuTimes(text) {
    const m = String(text || "").match(/^cpu\s+(.*)$/m);
    if (!m)
        return null;
    const f = m[1].trim().split(/\s+/).map(Number);
    const idle = (f[3] || 0) + (f[4] || 0);
    // guest and guest_nice are already inside user and nice.
    const total = f.slice(0, 8).reduce((s, v) => s + (v || 0), 0);
    return { idle: idle, total: total };
}

// CPU load in percent between two samples, one decimal (as dgop reports it).
function cpuUsage(prev, cur) {
    if (!prev || !cur || cur.total <= prev.total)
        return null;
    const busy = 1 - (cur.idle - prev.idle) / (cur.total - prev.total);
    return Math.round(Math.max(0, Math.min(1, busy)) * 1000) / 10;
}

// /proc/meminfo → { totalMB, usedMB, percent }; used = total − available, like dgop.
function memory(text) {
    const kb = key => {
        const m = String(text || "").match(new RegExp("^" + key + ":\\s+(\\d+)", "m"));
        return m ? Number(m[1]) : 0;
    };
    const total = kb("MemTotal"), avail = kb("MemAvailable");
    if (!total)
        return null;
    return { totalMB: Math.round(total / 1024), usedMB: Math.round((total - avail) / 1024), percent: Math.round((total - avail) / total * 1000) / 10 };
}

// One line of `nvidia-smi --query-gpu=utilization.gpu,memory.used,memory.total,temperature.gpu,
// pci.device_id,name --format=csv,noheader,nounits` → { load, vramUsedMB, vramTotalMB, temp, pciId,
// name } (NaN fields = null; pciId as lspci -nn writes it, "10de:2786", "" without the column).
function nvidia(line) {
    const raw = String(line || "").split(",");
    const f = raw.slice(0, 4).map(x => parseFloat(x));
    if (f.length < 4 || f.every(x => isNaN(x)))
        return null;
    const v = x => isNaN(x) ? null : x;
    const id = (raw[4] || "").trim().match(/^0x([0-9a-f]{4})([0-9a-f]{4})$/i);
    return { load: v(f[0]), vramUsedMB: v(f[1]), vramTotalMB: v(f[2]), temp: v(f[3]), pciId: id ? (id[2] + ":" + id[1]).toLowerCase() : "", name: raw.slice(5).join(",").trim() };
}

// Which hwmon chip carries the CPU temperature: AMD (k10temp, zenpower), Intel (coretemp),
// ARM boards (cpu_thermal). lines: "<dir> <name>" per hwmon.
const CPU_CHIPS = ["k10temp", "zenpower", "coretemp", "cpu_thermal"];
function cpuHwmon(lines) {
    const chips = String(lines || "").split("\n").map(l => l.trim().split(/\s+/)).filter(p => p.length === 2);
    for (const name of CPU_CHIPS) {
        const hit = chips.find(p => p[1] === name);
        if (hit)
            return hit[0];
    }
    return "";
}

// Thermal zones that are the CPU, where no hwmon chip is (a VM, a board whose chip has no
// driver): Intel's package, ACPI's CPU zone, ARM's. lines: "<dir> <type>" per zone.
const CPU_ZONES = ["x86_pkg_temp", "TCPU", "cpu-thermal", "cpu_thermal", "soc_thermal"];
function cpuZone(lines) {
    const zones = String(lines || "").split("\n").map(l => l.trim().split(/\s+/)).filter(p => p.length === 2);
    for (const type of CPU_ZONES) {
        const hit = zones.find(p => p[1] === type);
        if (hit)
            return hit[0];
    }
    return "";
}

// The file with the CPU temperature, from one listing: "hwmon <dir> <name>" and "zone <dir> <type>"
// lines. A hwmon chip first (its temp1 is the package or Tctl), else a thermal zone; "" = none.
function cpuSensor(lines) {
    const of = kind => String(lines || "").split("\n").filter(l => l.startsWith(kind + " ")).map(l => l.slice(kind.length + 1)).join("\n");
    const chip = cpuHwmon(of("hwmon"));
    if (chip)
        return chip + "/temp1_input";
    const zone = cpuZone(of("zone"));
    return zone ? zone + "/temp" : "";
}

// hwmon temp*_input and thermal_zone*/temp are millidegrees. 0 and below is a sensor that gives
// nothing (seen on chips not ready yet), not a temperature: null.
function milliToC(text) {
    const v = parseInt(String(text || "").trim(), 10);
    return isNaN(v) || v <= 0 ? null : Math.round(v / 1000);
}

// A temperature in °C as the bar shows it, in the Region & Location unit: "55°", "131°"; "" when
// there is none (null, NaN: no sensor, no card).
function degrees(celsius, fahrenheit) {
    if (celsius === null || celsius === undefined || isNaN(celsius))
        return "";
    return Math.round(fahrenheit ? celsius * 9 / 5 + 32 : celsius) + "°";
}
