.pragma library

// Batteries of devices that are not the computer's own: what UPower lists and what
// drift-controller-battery tells, as one list for Device Batteries and Quick Settings.
// A device: { id, name, kind, level (0..100, -1 unknown), word, charging }. `word` stands in for the
// number where the device only knows steps ("Low", "Normal").

// UPower's device type (UPowerDeviceType's names) -> kind; a type not here is not a device with a
// battery one looks at (line power, a UPS, the computer's own battery).
var KINDS = {
    "Mouse": "mouse",
    "Touchpad": "mouse",
    "Keyboard": "keyboard",
    "Gaming Input": "controller",
    "Headset": "headset",
    "Headphones": "headphones",
    "Speakers": "speaker",
    "Phone": "phone",
    "Tablet": "phone",
    "Pen": "pen"
};
var MATERIAL = { controller: "sports_esports", mouse: "mouse", keyboard: "keyboard", headset: "headset_mic", headphones: "headphones", speaker: "speaker", phone: "smartphone", pen: "stylus" };

function kindOf(typeName) {
    return KINDS[String(typeName || "").replace(/([a-z])([A-Z])/g, "$1 $2")] || "";
}
// The drawn icon (kit/bar Glyph); a kind without one is a battery.
function glyph(kind) {
    return ["controller", "mouse", "keyboard", "headset", "headphones", "speaker"].indexOf(kind) >= 0 ? kind : "battery";
}
function materialIcon(kind) {
    return MATERIAL[kind] || "battery_full";
}

// UPower's BatteryLevel -> word. The mouse behind a Unifying receiver knows only steps; UPower then
// makes up a percentage (55 for "normal") and says itself that it should be ignored. 1 ("none"):
// the percentage is real.
var WORDS = { 3: "Low", 4: "Critical", 6: "Normal", 7: "High", 8: "Full" };

// `<NativePath>\t<BatteryLevel>` lines -> { nativePath: word }.
function wordsFrom(text) {
    const out = {};
    for (const line of String(text || "").split("\n")) {
        const [path, level] = line.split("\t");
        if (path && WORDS[level])
            out[path] = WORDS[level];
    }
    return out;
}

// One line of drift-controller-battery -> its device, null while it is off.
function controllerFrom(line, name) {
    let m;
    try {
        m = JSON.parse(line);
    } catch (e) {
        return null;
    }
    if (!m || m.connected !== true)
        return null;
    return { id: "controller", name: name, kind: "controller", level: typeof m.level === "number" ? m.level : -1, word: "", charging: m.charging === true };
}

function low(d, line) {
    return !d.charging && (d.word !== "" ? d.word === "Low" || d.word === "Critical" : d.level >= 0 && d.level <= line);
}
// "80%", "Normal", "" while it is not known.
function value(d) {
    return d.word !== "" ? d.word : d.level >= 0 ? Math.round(d.level) + "%" : "";
}
function spoken(d, line) {
    const state = d.charging ? "charging" : d.word === "" && low(d, line) ? "low" : "";
    return (value(d) || "Connected") + (state ? ", " + state : "");
}

// Controllers first, then by name: a list that does not jump as levels change.
function sorted(devices) {
    const rank = d => d.kind === "controller" ? 0 : 1;
    return devices.slice().sort((a, b) => rank(a) - rank(b) || a.name.localeCompare(b.name) || a.id.localeCompare(b.id));
}

// What the pill shows: controllers while connected, every other device by `others`
// ("low", "always", "never").
function inPill(devices, others, line) {
    return devices.filter(d => d.kind === "controller" || others === "always" || (others === "low" && low(d, line)));
}

// One warning per discharge. told: ids already warned about; a device that charges, or is back
// above the line by a few percent, may warn again. A device that went (switched off) keeps its mark.
function alertStep(told, devices, line) {
    const next = Object.assign({}, told);
    const send = [];
    for (const d of devices) {
        if (low(d, line)) {
            if (!next[d.id])
                send.push(d);
            next[d.id] = true;
        } else if (d.charging || d.word !== "" || d.level > line + 5) {
            delete next[d.id];
        }
    }
    return { told: next, send: send };
}
function message(d) {
    return { summary: d.name + ": battery low", body: d.word !== "" ? "" : value(d) + " left", icon: "battery-caution" };
}
