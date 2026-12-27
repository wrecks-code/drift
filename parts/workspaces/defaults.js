.pragma library

// drift · Workspaces: every setting and its default (settings id driftWorkspaces). `drift apply`
// writes them into ~/.config/drift/workspaces-settings.lua (hypr/drift/workspaces.lua) through
// parts/workspaces/apply.py. No monitors = no workspace blocks: Hyprland's own workspaces, the keys
// on them (Super+1…9 on ids 1…9). One monitor: {"desc": "<description, as hyprctl monitors shows it>", "default": 21,
// "names": ["web", "ide"], "namesBefore": ["notes"], "keep": ["notes"], "persistent": false};
// names go to the default and up, namesBefore (in id order) to the ids right below it, keep lists
// names kept when empty, persistent keeps the default. The list's order is the blocks' order (left
// to right). startMonitor (a description, like a monitor's desc) and startWorkspace (a name from the
// blocks or an id): where the focus goes once at login; both empty = where Hyprland puts it.
// toWindows: a monitor whose visible workspace loses its last window goes to its workspace with the
// window used last; backToDefault: with none left, it goes to its default. The
// page: Settings.qml.
var defaults = {
    monitors: [],
    scroll: true,
    swapKeys: true,
    keys: true,
    toWindows: true,
    backToDefault: true,
    startMonitor: "",
    startWorkspace: "",
};
