.pragma library

// drift · Performance Monitor: every setting and its default. Read by the settings page, the widget or
// surface (via kit/qs/settings.js) and the tests; nowhere else may repeat a default.
var defaults = {
    cpuShow: "always",
    gpuShow: "always",
    ramShow: "always",
    cpuThreshold: 50,
    gpuThreshold: 50,
    ramThreshold: 80,
    showTemps: true,
    showTopApp: false,
    unit: "percent",
    labels: "text",
    dots: true,
    gpuPciId: "",
    vramShow: "always",
    vramThreshold: 80,
    vramStyle: "value"
};
