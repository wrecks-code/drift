.pragma library

// drift · Windows: every setting and its default. `drift apply` writes them into
// ~/.config/drift/hypr-settings.lua (parts/hypr/apply.py), which hypr/drift/look.lua loads.
var defaults = {
    gapsIn: 12,
    gapsOut: 12,
    border: 0,
    blur: 2,
    animations: true,
    // How a workspace switch moves: drift, sideways, upDown, fade, off.
    workspaceSwitch: "drift",
    centerFloating: true,
    // How tiled windows share a workspace: Hyprland 0.56's layouts dwindle (each new window
    // splits the focused one), master (one large, the rest stacked), scrolling (columns side by side,
    // scrolled), monocle (one at a time, full size).
    layout: "dwindle",
    basicKeys: true,
    moreKeys: true,
};
