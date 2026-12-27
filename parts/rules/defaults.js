.pragma library

// Window Rules: every setting and its default (settings id driftRules). `rules` are the rules added
// on the page, in order: {"app": "org.gnome.Calculator", "title": "", "place": "float", "size": "",
// "center": true, "workspace": "", "monitor": "", "pin": false, "opaque": false} (rules.js `fresh`).
// `drift apply` writes them to ~/.config/drift/rules-settings.lua (parts/rules/apply.py), which
// hypr/drift/rules.lua applies after Drift's own rules.
var defaults = {
    rules: [],
};
