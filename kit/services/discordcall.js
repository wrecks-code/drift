.pragma library

// What drift-voicecall says and which apps are Discord, for DiscordCall.qml and those who ask it.

var NOTHING = { connected: false, mute: false, deaf: false, call: null };

function read(line) {
    try {
        return Object.assign({}, NOTHING, JSON.parse(line));
    } catch (e) {
        return NOTHING;
    }
}

// An app name or key as PipeWire has it: Discord itself or one of its clients.
function isDiscord(name) {
    return /^(discord|legcord|vesktop|equibop|webcord|dorion|goofcord)/i.test(name || "");
}

// A mute by order (Home Assistant, a script), beside the user's own and the one while an app records.
// s: { call, mute, deaf, quiet, ownMute, ordered, after }; `press`: Discord's mute button, now.
function order(on, s) {
    const wait = after => ({ ordered: s.ordered, after: after, press: false });
    if (on) {
        if (!s.call)
            return wait(s.after);
        if (s.quiet)
            return wait(s.ownMute ? "" : "mute");
        return s.mute || s.deaf ? wait("") : { ordered: true, after: "", press: true };
    }
    if (s.quiet)
        return wait(s.ordered ? "unmute" : "");
    return { ordered: false, after: "", press: s.ordered && !s.deaf };
}

function afterQuiet(s) {
    if (s.after === "mute")
        return { ordered: true, after: "", press: true };
    if (s.after === "unmute")
        return { ordered: false, after: "", press: s.ordered && !s.deaf };
    return { ordered: s.ordered, after: "", press: false };
}
