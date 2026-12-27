.pragma library

// A Bluetooth headset's two modes: "music" (A2DP, stereo, no microphone) and "calls" (HSP/HFP
// with the microphone). Read from `pw-dump` (the Device objects' EnumProfile and Profile params),
// switched with `wpctl set-profile <device id> <profile index>`.
//
// PipeWire's bluez5 names (spa/plugins/bluez5/bluez5-device.c, 1.6): one profile per codec,
// "a2dp-sink-<codec>" and "headset-head-unit-<codec>"; the best codec of each gets the bare name
// ("a2dp-sink") and the highest priority. LE Audio: "bap-sink" (music), "bap-duplex" (calls).

function isMusic(name) {
    return /^(a2dp-sink|bap-sink)(-|$)/.test(name);
}
function isCalls(name) {
    return /^(headset-head-unit|bap-duplex)(-|$)/.test(name);
}

// "High Fidelity Playback (A2DP Sink, codec SBC-XQ)" -> "SBC-XQ"; none -> "".
function codecOf(description) {
    const m = /codec ([^)]+)\)/.exec(description || "");
    return m ? m[1].trim() : "";
}

// The usable profile of one kind with the highest priority (the best codec).
function best(profiles, test) {
    let pick = null;
    for (const p of profiles) {
        if (!p || typeof p.name !== "string" || !test(p.name) || p.available === "no")
            continue;
        if (!pick || (p.priority || 0) > (pick.priority || 0))
            pick = p;
    }
    return pick ? { index: pick.index, name: pick.name, codec: codecOf(pick.description) } : null;
}

// Bluetooth cards that offer both modes, from `pw-dump`'s JSON text (or the parsed array):
// [{ id, name, address, description, music, calls, active }], active = "music", "calls" or "".
// Anything else (a USB or built-in card, a speaker with only A2DP) is left out.
function cards(dump) {
    let objs = dump;
    if (typeof dump === "string") {
        try {
            objs = JSON.parse(dump);
        } catch (e) {
            return [];
        }
    }
    const out = [];
    for (const o of Array.isArray(objs) ? objs : []) {
        if (!o || o.type !== "PipeWire:Interface:Device" || !o.info)
            continue;
        const props = o.info.props || {};
        if (props["device.api"] !== "bluez5")
            continue;
        const params = o.info.params || {};
        const profiles = params.EnumProfile || [];
        const music = best(profiles, isMusic);
        const calls = best(profiles, isCalls);
        if (!music || !calls)
            continue;
        const now = (params.Profile || [])[0];
        const activeName = now && typeof now.name === "string" ? now.name : "";
        out.push({
            id: o.id,
            name: props["device.name"] || "",
            address: props["api.bluez5.address"] || props["device.string"] || "",
            description: props["device.description"] || "",
            music: music,
            calls: calls,
            active: isMusic(activeName) ? "music" : isCalls(activeName) ? "calls" : "",
            activeCodec: now ? codecOf(now.description) : ""
        });
    }
    return out;
}

// The card behind an output or input node (its `device.id`, else the Bluetooth address in the
// node's name, "bluez_output.AA_BB_CC_00_00_01.1"); null when it is not one of `list`.
function cardFor(list, node) {
    if (!node)
        return null;
    const p = node.properties || {};
    const id = p["device.id"];
    for (const c of list || [])
        if (id !== undefined && id !== null && String(c.id) === String(id))
            return c;
    const m = /^bluez_(?:output|input)\.([0-9A-Fa-f_:]{17})/.exec(node.name || "");
    if (!m)
        return null;
    const addr = m[1].replace(/_/g, ":").toUpperCase();
    for (const c of list || [])
        if (String(c.address).toUpperCase() === addr || c.name === "bluez_card." + m[1])
            return c;
    return null;
}

// Whether any node comes from a Bluetooth card (only then is pw-dump worth running).
function anyBluetooth(nodes) {
    for (const n of nodes || []) {
        const p = (n && n.properties) || {};
        if (p["device.api"] === "bluez5" || /^bluez_/.test((n && n.name) || ""))
            return true;
    }
    return false;
}

// The command that puts `card` into `mode` ("music" or "calls"); null when it cannot.
function switchCommand(card, mode) {
    const p = card && (mode === "music" ? card.music : mode === "calls" ? card.calls : null);
    if (!p || card.id === undefined || card.id === null || p.index === undefined)
        return null;
    return ["wpctl", "set-profile", String(card.id), String(p.index)];
}

// Form factor of every device in `pw-dump`'s JSON text (or parsed array): { "<device id>": "headset" }.
// A device without one maps to "", so a device seen once is never read again. PipeWire keeps
// `device.form-factor` on the device (the card), not on its nodes.
function formFactors(dump) {
    let objs = dump;
    if (typeof dump === "string") {
        try {
            objs = JSON.parse(dump);
        } catch (e) {
            return {};
        }
    }
    const out = {};
    for (const o of Array.isArray(objs) ? objs : [])
        if (o && o.type === "PipeWire:Interface:Device" && o.info)
            out[String(o.id)] = (o.info.props || {})["device.form-factor"] || "";
    return out;
}

// Whether some node belongs to a device `forms` has not seen (then pw-dump is worth running).
function unknownDevice(nodes, forms) {
    for (const n of nodes || []) {
        const id = ((n && n.properties) || {})["device.id"];
        if (id !== undefined && id !== null && !((forms || {}).hasOwnProperty(String(id))))
            return true;
    }
    return false;
}
