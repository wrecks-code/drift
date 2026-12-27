.pragma library

// Screen & Sleep: every setting and its default (settings id driftIdle). `drift apply` writes them
// into ~/.config/drift/hypridle.conf (drift-idle.service) and lid-settings.lua (hypr/drift/lid.lua)
// through parts/idle/apply.py. Minutes: 0 = never. The page: Settings.qml.
var defaults = {
    screenOffMinutes: 15,
    lockMinutes: 15,
    suspendMinutes: 60,
    lockBeforeSuspend: true,
    // Other times on battery: off, the times above serve both.
    batteryTimes: false,
    batteryScreenOffMinutes: 5,
    batteryLockMinutes: 5,
    // Never: switching battery times on must not turn suspend on, which some hardware does not survive.
    batterySuspendMinutes: 0,
    // Dim the backlight this long before the screens go off; 0: no dim step.
    dimSeconds: 0,
    lidClosed: "suspend",
    // The lid closed with no other screen on (a laptop in a bag): suspend, hibernate, lock, nothing.
    lidUndocked: "suspend",
};
