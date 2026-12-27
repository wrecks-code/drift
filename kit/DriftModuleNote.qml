import QtQuick

// The one warning a page shows while the Hyprland config does not load Drift's module
// (`require("drift")`), so what it writes would not apply: Autostart and Displays.
DriftNote {
    kind: "warning"
    text: "Not set up: hyprland.lua does not load Drift's module (require(\"drift\"))"
}
