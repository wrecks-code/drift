.pragma library
.import "../../kit/qs/settings.js" as DS

// drift · Quick Settings: which groups show in which order, and what each draws.

var GROUPS = ["network", "vpn", "bluetooth", "audio", "microphone", "brightness", "battery", "idleInhibitor", "doNotDisturb"];

// The popout's sections, top to bottom, and the setting that shows each.
var SECTIONS = [
    { id: "user", key: "showUser" },
    { id: "sliders", key: "showSliders" },
    { id: "powerProfile", key: "showPowerProfile" },
    { id: "tiles", key: "showTiles" },
    { id: "drives", key: "showDrives" },
    { id: "devices", key: "showDevices" }
];

// The popout's tiles in their default order, and the setting that shows each. The first six were
// there first and are on by default; the rest are off until switched on. `title` and `icon`
// name a tile in the popout's "Add" row.
var TILES = [
    { id: "wifi", key: "showTileWifi", title: "Wi-Fi", icon: "wifi" },
    { id: "bluetooth", key: "showTileBluetooth", title: "Bluetooth", icon: "bluetooth" },
    { id: "vpn", key: "showTileVpn", title: "VPN", icon: "vpn_key" },
    { id: "nightLight", key: "showTileNightLight", title: "Night light", icon: "nightlight" },
    { id: "doNotDisturb", key: "showTileDoNotDisturb", title: "Do not disturb", icon: "do_not_disturb_on" },
    { id: "keepAwake", key: "showTileKeepAwake", title: "Keep awake", icon: "coffee" },
    { id: "microphone", key: "showTileMicrophone", title: "Microphone", icon: "mic" },
    { id: "powerSaver", key: "showTilePowerSaver", title: "Power saver", icon: "energy_savings_leaf" },
    { id: "screenshot", key: "showTileScreenshot", title: "Screenshot", icon: "screenshot_region" },
    { id: "recording", key: "showTileRecording", title: "Screen recording", icon: "screen_record" },
    { id: "clipboard", key: "showTileClipboard", title: "Clipboard", icon: "content_paste" },
    { id: "wallpaper", key: "showTileWallpaper", title: "Wallpaper", icon: "wallpaper" },
    { id: "displays", key: "showTileDisplays", title: "Displays", icon: "monitor" },
    { id: "streaming", key: "showTileStreaming", title: "Game streaming", icon: "cast" },
    { id: "lock", key: "showTileLock", title: "Lock", icon: "lock" },
    { id: "audioOutput", key: "showTileAudioOutput", title: "Audio output", icon: "volume_up" },
    { id: "audioInput", key: "showTileAudioInput", title: "Audio input", icon: "mic" },
    { id: "airplane", key: "showTileAirplane", title: "Airplane mode", icon: "airplanemode_active" }
];

// A saved order (["vpn", "network"], or the comma text of before) of `ids`: unknown ids
// dropped, missing ones appended in default order.
function ordered(saved, ids) {
    const picked = DS.list(saved).filter(s => ids.indexOf(s) !== -1);
    const out = [];
    for (const id of picked.concat(ids))
        if (out.indexOf(id) === -1)
            out.push(id);
    return out;
}

// The bar icons in their saved order.
function order(saved) {
    return ordered(saved, GROUPS);
}

// The popout's sections and tiles in their saved order (sectionOrder, tileOrder).
function sections(saved) {
    return ordered(saved, SECTIONS.map(s => s.id));
}
function tiles(saved) {
    return ordered(saved, TILES.map(t => t.id));
}

// Editing the tiles in the popout writes what Quick Settings' page writes: a tile's
// `show…` key, and `tileOrder` as the whole list of ids (the page's reorder list holds them all).
// Each returns the [key, value] pairs for one write.
function removeTile(id) {
    const entry = TILES.find(t => t.id === id);
    return entry ? [[entry.key, false]] : [];
}
// Shown again, at the end of the tiles.
function addTile(saved, id) {
    const entry = TILES.find(t => t.id === id);
    if (!entry)
        return [];
    return [[entry.key, true], ["tileOrder", tiles(saved).filter(t => t !== id).concat([id])]];
}
// `id` moved `by` places (-1 earlier, +1 later) among the tiles in `visible` (the ones the popout
// shows, in order): it takes the place of that neighbour in the whole list. [] at either end.
function moveTile(saved, visible, id, by) {
    const at = visible.indexOf(id);
    const to = at + by;
    if (at < 0 || to < 0 || to >= visible.length || by === 0)
        return [];
    return [["tileOrder", placeTile(saved, id, visible[to], by > 0)]];
}
// The whole order with `id` put just before `other` (or just after it with `after`).
function placeTile(saved, id, other, after) {
    const rest = tiles(saved).filter(t => t !== id);
    const at = rest.indexOf(other);
    rest.splice(at < 0 ? rest.length : at + (after ? 1 : 0), 0, id);
    return rest;
}

// Whether `conf` shows section or tile `id` of `list` (SECTIONS or TILES); an unknown id does not.
function shown(conf, list, id) {
    const entry = list.find(e => e.id === id);
    return !!entry && conf?.[entry.key] !== false;
}

// Mouse wheel notches (120) step 5%; touchpads add up their small deltas to 1% per 100.
// Returns { step, acc } with the touchpad's new running total.
function wheel(delta, acc) {
    if (Math.abs(delta) >= 120 && Math.abs(delta) % 120 === 0)
        return { step: delta > 0 ? 5 : -5, acc: acc };
    const sum = acc + delta;
    if (Math.abs(sum) < 100)
        return { step: 0, acc: sum };
    return { step: sum > 0 ? 1 : -1, acc: 0 };
}

// The Glyph kind for the brightness device's Material icon name.
function brightnessKind(iconName) {
    return iconName === "keyboard" ? "keyboard" : (iconName === "lightbulb" ? "bulb" : "sun");
}
function brightnessLevel(iconName) {
    return iconName === "brightness_low" ? 1 : (iconName === "brightness_high" ? 3 : 2);
}

// The Material Symbols battery icon for a level (0..100).
function batteryIcon(level, charging, available) {
    if (!available)
        return "battery_std";
    if (charging) {
        const steps = [[90, "full"], [80, "90"], [60, "80"], [50, "60"], [30, "50"], [20, "30"]];
        for (const s of steps)
            if (level >= s[0])
                return "battery_charging_" + s[1];
        return "battery_charging_20";
    }
    const steps = [[95, "battery_full"], [85, "battery_6_bar"], [70, "battery_5_bar"], [55, "battery_4_bar"], [40, "battery_3_bar"], [25, "battery_2_bar"], [10, "battery_1_bar"]];
    for (const s of steps)
        if (level >= s[0])
            return s[1];
    return "battery_alert";
}
