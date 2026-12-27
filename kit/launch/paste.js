.pragma library

// How a Drift surface puts something on the clipboard and into the window you came from
// (drift · Clipboard, the launcher's emoji and calculator rows). Start the command with
// Launch.app(): its own scope, so wl-copy, which keeps serving the clipboard, outlives a restart
// of the surface. Paste only once the surface has let go of the keyboard.

// Terminals paste with Ctrl+Shift+V.
function isTerminal(cls) {
    const c = String(cls || "").toLowerCase();
    return /ghostty|kitty|alacritty|foot|wezterm|konsole|terminal|xterm|\bterm$/.test(c);
}

// `copy`: the shell line that fills the clipboard from "$1" and "$2". With `paste` the paste keys
// follow: Ctrl+V, Ctrl+Shift+V in terminals.
function command(copy, arg1, arg2, paste, terminal) {
    const script = copy + "\n[ \"$3\" = 1 ] || exit 0\nsleep 0.15\n"
        + "if [ \"$4\" = 1 ]; then wtype -M ctrl -M shift -k v -m shift -m ctrl; else wtype -M ctrl -k v -m ctrl; fi";
    return ["sh", "-c", script, "sh", String(arg1), String(arg2), paste ? "1" : "0", terminal ? "1" : "0"];
}

function textCommand(text, paste, terminal) {
    return command("printf %s \"$1\" | wl-copy", text, "", paste, terminal);
}
