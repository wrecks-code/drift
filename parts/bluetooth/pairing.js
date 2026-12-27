.pragma library

// What the Bluetooth pairing prompt shows and sends for one ask of drift-bt-agent
// ({ id, kind, device, name, code, entered, service }). Kinds: "show-passkey", "show-pin" (type the code on
// the device), "confirm" (compare the code), "pin", "passkey" (type what the device needs),
// "authorize" (the device pairs from its side), "service" (an untrusted device wants a service).

function isShow(ask) {
    return ask?.kind === "show-passkey" || ask?.kind === "show-pin";
}

function title(ask) {
    const name = ask?.name || "A device";
    switch (ask?.kind) {
    case "authorize":
        return name + " wants to pair";
    case "service":
        return "Allow " + name + "?";
    }
    return "Pair " + name;
}

function line(ask) {
    const name = ask?.name || "the device";
    switch (ask?.kind) {
    case "show-passkey":
        return "Type this code on " + name + ", then press Enter.";
    case "show-pin":
        return "Type this PIN on " + name + ", then press Enter.";
    case "confirm":
        return "Pair only if " + name + " shows the same code.";
    case "pin":
        return "Enter the PIN of " + name + ". It shows on the device or is in its manual.";
    case "passkey":
        return "Enter the code that " + name + " shows.";
    case "authorize":
        return "Pair only if you started pairing on " + name + ".";
    case "service":
        return name + " wants to use " + (ask.service || "a service") + ".";
    }
    return "";
}

// The code in two groups of three ("123 456"); a PIN that isn't six digits as it is.
function codeText(code) {
    const c = String(code || "");
    return /^[0-9]{6}$/.test(c) ? c.slice(0, 3) + " " + c.slice(3) : c;
}

// The field to type in: { key, label } or null.
function field(ask) {
    switch (ask?.kind) {
    case "pin":
        return { key: "pin", label: "PIN" };
    case "passkey":
        return { key: "passkey", label: "Code" };
    }
    return null;
}

// Whether what was typed can go to BlueZ: a PIN of 1–16 letters and digits, a code of up to six digits.
function valid(ask, text) {
    switch (ask?.kind) {
    case "pin":
        return /^[A-Za-z0-9]{1,16}$/.test(text || "");
    case "passkey":
        return /^[0-9]{1,6}$/.test(text || "");
    }
    return !isShow(ask) && !!ask;
}

// The answer for yes: { ok: true } plus the PIN or code.
function answer(ask, text) {
    const f = field(ask);
    const out = { ok: true };
    if (f)
        out[f.key] = text;
    return out;
}

// The buttons: yes ("" = none, the show kinds only wait) and no.
function yesLabel(ask) {
    return isShow(ask) ? "" : ask?.kind === "service" ? "Allow" : "Pair";
}
function noLabel(ask) {
    return ask?.kind === "service" ? "Don't allow" : "Cancel";
}

// How long after a yes the same device asking again means the pairing did not work.
var RETRY_MS = 120000;

// The prompt's wrong-answer line: "" unless `ask` comes from the device `lastYes` ({ device, at })
// answered within RETRY_MS of `now`.
function wrong(ask, lastYes, now) {
    if (!ask || !lastYes || !ask.device || ask.device !== lastYes.device || now - lastYes.at > RETRY_MS)
        return "";
    return (ask.name || "The device") + " did not pair. Check the code and try again.";
}
