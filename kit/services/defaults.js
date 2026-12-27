.pragma library

// driftServices, the settings of the kit's services that belong to no page: every key and its
// default. Read by kit/services/ServiceSettings.qml and `drift lint`; nowhere else may repeat a
// default. appIdSubstitutions: [{ pattern, replacement, type: "exact" | "contains" | "regex" }],
// for apps whose window class names no desktop entry (kit/qs/AppInfo.qml).
var defaults = {
    appIdSubstitutions: []
};
