.pragma library

// What drift · Voice Call shows, on plain objects so it is testable.

// The others' faces in the pill: { faces: [member], more: <how many are left out> }. With more
// people than `most` the first ones stay, but whoever talks is always among them.
function faces(call, mode, most) {
    const others = (call ? call.members : []).filter(m => !m.me);
    if (mode === "talking")
        return { faces: others.filter(m => m.talking).slice(0, most), more: 0 };
    const shown = others.slice(0, most);
    for (const m of others.slice(most).filter(m => m.talking)) {
        const quiet = shown.map(s => s.talking).lastIndexOf(false);
        if (quiet === -1)
            break;
        shown.splice(quiet, 1);
        shown.push(m);
    }
    return { faces: shown, more: others.length - shown.length };
}

// What somebody's row says besides talking: "" | "mute" | "deaf" (deaf is mute too, as in Discord).
function silence(m) {
    return m.deaf ? "deaf" : m.mute ? "mute" : "";
}

// The popout's heading: the channel, or for a call without one the other people.
function title(call) {
    return call ? call.name || call.members.filter(m => !m.me).map(m => m.name).join(", ") || "Call" : "Voice Call";
}

// A person's volume from the slider: around 100% it holds, that is where it does nothing.
function snap(percent) {
    return Math.abs(percent - 100) < 6 ? 100 : Math.round(percent);
}
