.pragma library

// Audio logic on plain objects, so it is testable. Modelled on DankMaterialShell (MIT)'s AudioService.
// A node is { name, description, nickname, isSink, isStream, audio: { volume, muted }, properties }.

// Outputs (sinks) or inputs (sources) offered to the user: real devices with audio, minus the
// ones hidden in the settings; never app streams.
function devices(nodes, sinks, hidden) {
    const skip = hidden || [];
    return (nodes || []).filter(n => n && n.audio && !!n.isSink === !!sinks && !n.isStream && skip.indexOf(n.name) === -1);
}

// The name a person reads: the description first, generic fallbacks last.
function displayName(node) {
    if (!node)
        return "";
    const p = node.properties || {};
    const name = node.name || "";
    if (p["node.description"] && p["node.description"] !== name)
        return p["node.description"];
    if (node.description && node.description !== name)
        return node.description;
    if (p["device.description"])
        return p["device.description"];
    if (node.nickname && node.nickname !== name)
        return node.nickname;
    if (name.indexOf("analog-stereo") !== -1)
        return "Built-in Audio Analog Stereo";
    if (name.indexOf("bluez") !== -1)
        return "Bluetooth Audio";
    if (name.indexOf("usb") !== -1)
        return "USB Audio";
    if (name.indexOf("hdmi") !== -1)
        return "HDMI Audio";
    return name;
}

function silent(node) {
    const a = node && node.audio;
    return !!a && (a.muted || a.volume === 0);
}

// 0 = silent or no device, 1 = low (up to a third), 2 = louder.
function level(node) {
    const a = node && node.audio;
    if (!a || a.muted || a.volume === 0)
        return 0;
    return a.volume <= 0.33 ? 1 : 2;
}

// The Material Symbols icon name for a node, for hosts that draw with that font.
function iconName(node) {
    const a = node && node.audio;
    if (!a || a.muted)
        return "volume_off";
    if (a.volume === 0)
        return "volume_mute";
    return a.volume <= 0.33 ? "volume_down" : "volume_up";
}

// Percent (0..max) to a Pipewire volume (0..1+); garbage keeps the current value.
function clampPercent(percent, max, current) {
    const p = Number(percent);
    if (!isFinite(p))
        return current;
    return Math.max(0, Math.min(max > 0 ? max : 100, p)) / 100;
}

// Whether a step up (`dir` 1) or down (-1) leaves the volume as it is: `percent` is at that end and
// nothing is muted (a step unmutes). PipeWire then reports nothing, so the OSD is told.
function atEnd(percent, max, muted, dir) {
    return !muted && percent === (dir > 0 ? max : 0);
}

// ---- volume per app ----

// The apps that play (input false) or record (input true), one entry per app, from Pipewire's
// stream nodes: { key, name, icon, input, nodes }. Streams of one app (a browser's tabs) are one
// entry; a stream that ends leaves the node list and takes its entry with it. Programs that only run
// other apps (RUNNERS: Electron, Wine) are told apart by the app's name. Peak meters and other
// monitor streams (stream.monitor) are no app, nor are system sounds (SystemSounds). Sorted by name.
var RUNNERS = /^(electron\d*|wine(64)?(-preloader)?|java|python[\d.]*)$/i;
function apps(nodes, input) {
    const want = input ? "Stream/Input/Audio" : "Stream/Output/Audio";
    const byKey = {};
    const out = [];
    (nodes || []).forEach(n => {
        const p = (n && n.properties) || {};
        if (!n || !n.audio || !n.isStream || p["media.class"] !== want || p["stream.monitor"] === "true" || p["media.role"] === "Notification")
            return;
        const binary = p["application.process.binary"] || "";
        const name = p["application.name"] || binary || n.description || n.name || "App";
        const key = (RUNNERS.test(binary) ? name : binary || name).toLowerCase();
        if (!byKey[key]) {
            byKey[key] = { key: key, name: name, icon: p["application.icon-name"] || binary.toLowerCase() || "", input: !!input, nodes: [] };
            out.push(byKey[key]);
        }
        byKey[key].nodes.push(n);
    });
    return out.sort((a, b) => a.name.localeCompare(b.name));
}

// An app's volume (the loudest of its streams, 0..1) and whether it is muted (all of them are).
function appVolume(app) {
    return (app && app.nodes || []).reduce((v, n) => Math.max(v, n.audio ? n.audio.volume : 0), 0);
}
function appMuted(app) {
    const list = (app && app.nodes || []).filter(n => n.audio);
    return list.length > 0 && list.every(n => n.audio.muted);
}

// ---- system sounds ----

// WirePlumber keeps one volume for every stream with the role Notification, whichever program plays
// it (pavucontrol's "System Sounds"), in its metadata `route-settings` under this key.
var SYSTEM_KEY = "restore.stream.Output/Audio.media.role:Notification";

// { volume (0..1 as the sliders count, the cube root), muted } from a line of `pw-metadata`; null for
// any other line.
function systemSounds(line) {
    const m = /key:'([^']*)' value:'(.*)' type:/.exec(line || "");
    if (!m || m[1] !== SYSTEM_KEY)
        return null;
    try {
        const v = JSON.parse(m[2]);
        const loudest = Math.max.apply(null, v.volumes && v.volumes.length ? v.volumes : [1]);
        return { volume: Math.min(1, Math.cbrt(loudest * (v.volume ?? 1))), muted: v.mute === true };
    } catch (e) {
        return null;
    }
}
function linear(volume) {
    return Math.pow(volume, 3).toFixed(6);
}
// Every number with its decimals: from a plain 1 WirePlumber makes a volume no stream takes, and the
// sounds are silent.
function systemSoundsCommand(volume, muted) {
    const v = linear(volume);
    const value = '{ "volume": 1.000000, "mute": ' + !!muted + ', "volumes": [ ' + v + ", " + v + ' ], "channels": [ "FL", "FR" ] }';
    return ["pw-metadata", "-n", "route-settings", "0", SYSTEM_KEY, value, "Spa:String:JSON"];
}
// pw-play sets its own volume over WirePlumber's as it starts, and WirePlumber would keep that one for
// all system sounds: so it is told the volume, and WirePlumber to leave this stream alone.
function playCommand(file, volume) {
    return ["pw-play", "--media-role=Notification", "--properties={ state.restore-props = false }", "--volume=" + linear(volume), file];
}
