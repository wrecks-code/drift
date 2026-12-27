.pragma library

// drift · Autostart: every setting and its default. The entries live in ~/.config/drift/autostart,
// read and written by drift-autostart.
var defaults = {
    // Installed apps' autostart entries the user switched on or off against their default, by
    // entry id ("update-notifier.desktop"). drift-autostart reads them at login.
    installedOn: [],
    installedOff: [],
    // What happens at login with the apps that were open before: "off" (nothing is recorded either),
    // "ask" (a notification with a button) or "always".
    pickUp: "off",
};
