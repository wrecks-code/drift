.pragma library

// What is recording, judged by where each Pipewire link reads from (not by app names).
// A node here: { name, mediaClass, props, muted }; a link: { active, source, target }.
// - camera: a video stream reading a camera device (v4l2/libcamera).
// - screen: a video stream reading anything else (the portal's screen cast).
// - mic: an audio stream reading a real source (not a speaker monitor), neither side muted.
// "quickshell" targets are level meters inside the shell itself.

function appOf(n) {
    const p = n.props || {};
    return p["application.name"] || p["application.process.binary"] || n.description || n.name || "";
}

function isCamera(n) {
    const p = n.props || {};
    return p["media.role"] === "Camera" || /^(v4l2|libcamera)/.test(p["device.api"] || "") || /^(v4l2|libcamera)_/.test(n.name || "");
}

function classify(links) {
    const r = { screen: [], camera: [], mic: [] };
    for (const l of links || []) {
        const s = l.source, t = l.target;
        if (!l.active || !s || !t || t.name === "quickshell")
            continue;
        if (t.mediaClass === "Stream/Input/Video")
            (isCamera(s) ? r.camera : r.screen).push(appOf(t));
        else if (t.mediaClass === "Stream/Input/Audio" && /^Audio\/(Source|Duplex)/.test(s.mediaClass || "") && !t.muted && !s.muted)
            r.mic.push(appOf(t));
    }
    return r;
}

// Process names holding /dev/video* open, Pipewire itself left out (its readers are links).
function cameraProcesses(text) {
    return String(text || "").split("\n").map(s => s.trim()).filter(c => c !== "" && !/^(pipewire|wireplumber)$/.test(c));
}

function uniq(list) {
    return list.filter((x, i) => list.indexOf(x) === i);
}

// Hyprland `screencastv2` event data ("1,monitor,DP-4") applied to the open casts. Only
// monitor captures count: a window capture's stop event carries the window's title at that
// moment, so a title that changed during it left the start's entry open for good (seen
// nested), and the window captures Hyprland sees are the shell's own previews (side card,
// switcher, overview); a portal window share shows up as a PipeWire stream instead.
function castEvent(casts, data) {
    const a = String(data || "").split(",");
    const out = Object.assign({}, casts);
    if (a[1] !== "monitor")
        return out;
    const key = a.slice(1).join(",");
    if (a[0] === "1")
        out[key] = true;
    else
        delete out[key];
    return out;
}

// The open casts without the one on a monitor that was unplugged ("monitorremoved>>DP-4"):
// its stop may never come.
function monitorGone(casts, name) {
    const out = Object.assign({}, casts);
    delete out["monitor," + name];
    return out;
}

// The connector names of the open monitor captures ("monitor,DP-4" → "DP-4").
function castMonitors(casts) {
    return Object.keys(casts || {}).map(k => k.slice("monitor,".length));
}
