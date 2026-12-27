.pragma library

// Device ids are "<class>:<name>" ("backlight:intel_backlight", "ddc:i2c-10"): saved pins and the
// last-used device name them. Modelled on DankMaterialShell (MIT)'s brightness service. A device: { id, class, name, connector, value, max }.

// `brightnessctl -m -l`: name,class,current,percent,max per line. Backlights, and LEDs only when
// they light a keyboard (not network-port or caps-lock LEDs).
function parseBrightnessctl(text) {
    const out = [];
    for (const line of String(text || "").split("\n")) {
        const f = line.trim().split(",");
        if (f.length < 5)
            continue;
        const cls = f[1] === "backlight" ? "backlight" : (f[1] === "leds" && /kbd_backlight/.test(f[0]) ? "leds" : "");
        if (!cls)
            continue;
        out.push({ id: cls + ":" + f[0], class: cls, name: f[0], connector: "", value: Number(f[2]) || 0, max: Number(f[4]) || 0 });
    }
    return out;
}

// `ddcutil detect --terse`: one block per display; "Invalid display" blocks are skipped.
function parseDdcDetect(text) {
    const out = [];
    for (const block of String(text || "").split(/\n\s*\n/)) {
        if (!/^\s*Display \d+/m.test(block))
            continue;
        const bus = block.match(/I2C bus:\s*\/dev\/i2c-(\d+)/);
        if (!bus)
            continue;
        const conn = block.match(/DRM connector:\s*card\d+-(\S+)/);
        const mon = block.match(/Monitor:\s*([^:\n]*):([^:\n]*):/);
        out.push({ id: "ddc:i2c-" + bus[1], class: "ddc", name: mon ? mon[2].trim() : "i2c-" + bus[1], connector: conn ? conn[1] : "", bus: Number(bus[1]), value: -1, max: 100 });
    }
    return out;
}

// `ddcutil getvcp 10 --terse`: "VCP 10 C <current> <max>".
function parseVcp(text) {
    const m = String(text || "").match(/VCP\s+10\s+C\s+(\d+)\s+(\d+)/);
    return m ? { value: Number(m[1]), max: Number(m[2]) } : null;
}

function percent(dev) {
    if (!dev || dev.value < 0 || !(dev.max > 0))
        return -1;
    return Math.round(dev.value / dev.max * 100);
}

// Raw device value for a percentage; backlights and monitors never go fully dark.
function rawFor(dev, pct) {
    const p = Math.max(dev.class === "leds" ? 0 : 1, Math.min(100, Math.round(Number(pct) || 0)));
    return Math.round(p / 100 * (dev.max > 0 ? dev.max : 100));
}

// The device a slider starts on: a laptop panel, else the first monitor, else anything.
function defaultDevice(devices, preferred) {
    const list = devices || [];
    if (preferred && list.some(d => d.id === preferred))
        return preferred;
    const panel = list.find(d => d.class === "backlight");
    if (panel)
        return panel.id;
    const other = list.find(d => d.id.indexOf("kbd") === -1);
    return other ? other.id : (list.length ? list[0].id : "");
}

// The Material Symbols icon for a device at a percentage.
function iconName(dev, pct) {
    if (!dev)
        return "brightness_medium";
    if (dev.class === "leds")
        return dev.name.indexOf("kbd") !== -1 ? "keyboard" : "lightbulb";
    if (pct === undefined || pct < 0)
        return "brightness_medium";
    return pct <= 33 ? "brightness_low" : (pct <= 66 ? "brightness_medium" : "brightness_high");
}
