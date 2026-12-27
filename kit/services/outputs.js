.pragma library

// What kind of output a PipeWire sink is, from what PipeWire knows about it: Quick Settings (the volume icon in
// the bar, a Glyph kind, and its settings list), Quick Settings' chooser, drift · Sound and the OSD follow it. Works on a saved
// name alone too (a device that isn't connected right now): Bluetooth and HDMI show in the name.
// `forms` is Audio.deviceForms: PipeWire keeps `device.form-factor` on the node's device, not the node.
function kind(node, forms) {
    if (!node)
        return "speaker";
    const name = String(node.name ?? "");
    const p = node.properties ?? {};
    if (name.startsWith("bluez_output"))
        return "headphones";
    const id = p["device.id"];
    const form = p["device.form-factor"] || (id !== undefined && id !== null ? (forms ?? {})[String(id)] : "") || "";
    if (form === "headset")
        return "headset";
    if (form === "headphone" || form === "headphones")
        return "headphones";
    if (/hdmi|displayport/i.test(name + " " + (p["device.profile.description"] ?? "")))
        return "display";
    return "speaker";
}

// The same kinds as Material icon names, for the output list and settings rows.
function materialIcon(k) {
    return ({ headset: "headset_mic", headphones: "headphones", display: "tv", speaker: "speaker" })[k] ?? "speaker";
}
