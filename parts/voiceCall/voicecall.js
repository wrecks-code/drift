.pragma library

// What drift · Voice Call shows, on plain objects so it is testable.

// Everybody in the call, the user first: beside their microphone in the pill, on top in the popout.
function people(call) {
    const all = call ? call.members : [];
    return all.filter(m => m.me).concat(all.filter(m => !m.me));
}

// The faces in the pill: { faces: [member], more: <how many are left out> }. With more people than
// `most` the first ones stay, but whoever talks is among them; the user always is.
function faces(call, mode, most) {
    const all = people(call);
    if (mode === "talking")
        return { faces: all.filter(m => m.talking).slice(0, most), more: 0 };
    const shown = all.slice(0, most);
    for (const m of all.slice(most).filter(m => m.talking)) {
        const quiet = shown.map(s => s.talking || s.me).lastIndexOf(false);
        if (quiet === -1)
            break;
        shown.splice(quiet, 1);
        shown.push(m);
    }
    return { faces: shown, more: all.length - shown.length };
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
