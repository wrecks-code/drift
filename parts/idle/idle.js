.pragma library
.import "../../kit/bar/duration.js" as Dur

// Screen & Sleep page: the choices for the minute settings and the lid (with an external monitor on, LID,
// and without, LID_UNDOCKED).

var SCREEN = [0, 5, 10, 15, 30, 60];
var LOCK = [0, 5, 10, 15, 30, 60];
var SUSPEND = [0, 15, 30, 60, 120];

function label(m) {
    if (m === 0)
        return "Never";
    return Dur.spoken(m * 60000);
}

// [{label, value}] for presets, plus the stored value when it is none of them (set by hand), so the
// row never shows a different choice than the one that is applied.
function options(presets, current) {
    const all = presets.includes(current) ? presets.slice() : presets.concat([current]);
    // "Never" (0) first, then ascending.
    all.sort((a, b) => (a === 0 ? -1 : b === 0 ? 1 : a - b));
    return all.map(m => ({ label: label(m), value: m }));
}

var LID = [
    { value: "nothing", label: "Nothing", does: "Closing the lid does nothing: screens stay on, nothing locks or suspends." },
    { value: "screenOff", label: "Screen off", does: "Closing the lid turns the laptop's own screen off (external screens stay on) and opening it turns it on again." },
    { value: "lock", label: "Lock", does: "Closing the lid locks the session and turns the laptop's own screen off." },
    { value: "suspend", label: "Suspend", does: "Closing the lid leaves a docked laptop running, as logind does; the setting below decides once no external monitor is on." },
    { value: "hibernate", label: "Hibernate", does: "Closing the lid hibernates the PC, also with an external monitor on. Needs a resume swap." }
];

// The lid closed with no other screen on: what a laptop in a bag does.
var LID_UNDOCKED = [
    { value: "suspend", label: "Suspend", does: "With no external monitor on, closing the lid suspends the PC. On a laptop whose Wi-Fi does not survive suspend, pick another choice." },
    { value: "hibernate", label: "Hibernate", does: "With no external monitor on, closing the lid hibernates the PC. Needs a resume swap." },
    { value: "lock", label: "Lock and screen off", does: "With no external monitor on, closing the lid locks the session and turns the screen off. The PC keeps running." },
    { value: "nothing", label: "Nothing", does: "With no external monitor on, closing the lid does nothing: the screen stays on, nothing locks or suspends." }
];

function lidText(value, list) {
    const l = (list || LID).find(x => x.value === value);
    return l ? l.does : "";
}
