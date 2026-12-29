.pragma library

// What drift-discord-call says and which apps are Discord, for DiscordCall.qml and those who ask it.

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
