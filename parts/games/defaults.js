.pragma library

// drift · Games: every setting and its default (settings id driftGames). `drift apply` writes them
// into ~/.config/drift/games-settings.lua (hypr/drift/games.lua) through parts/games/apply.py.
// enabled: false = the Hyprland module does nothing (no rule, no key, no handler), as on a machine
// without games. The rest counts only while it is on:
// ownWorkspace: each game on a fresh workspace of `monitor`, fullscreen; launchers windowed on one
// shared workspace. steamWorkspace: the Steam client on its own workspace there, its dialogs float.
// monitor: the start of a monitor's description, "" = the focused monitor. wineTray: Wine apps'
// tray icons in the bar through xembedsniproxy, its windows out of sight.
// focusedGameFirst: the focused game's systemd units get a larger CPU share (drift-game-share). The page: Settings.qml.
var defaults = {
    enabled: false,
    ownWorkspace: true,
    steamWorkspace: true,
    monitor: "",
    wineTray: true,
    focusedGameFirst: false,
};
