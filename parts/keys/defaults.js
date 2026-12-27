.pragma library

// Keys: every setting and its default (settings id driftKeys). `binds` are the keys added on the
// page, in the order they were added: {"key": "SUPER + SHIFT + B", "action": "app", "arg":
// "firefox", "description": ""} (description: what the user typed); the actions are keys.js `actions`. `drift apply` writes them
// to ~/.config/drift/keys-settings.lua (parts/keys/apply.py), which hypr/drift/keys.lua binds.
var defaults = {
    binds: [],
};
