.pragma library

// Appearance: every setting and its default. Read by the settings page, the widget or
// surface (via kit/qs/settings.js) and the tests; nowhere else may repeat a default.
var defaults = {
    style: "pop",
    speed: 100,
    cascade: false,
    reduceMotion: false,
    panelColor: "dark",
    panelOpacity: 100,
    cornerRounding: 100,
    shadow: true,
    dim: 60,
    font: "Manrope",
    monoFont: "JetBrains Mono",
    // Text size in GTK and Qt apps: small / normal / large / larger (theme.py TEXT_SCALE);
    // Drift's own surfaces keep their own sizes.
    textSize: "normal"
};
