.pragma library

// drift · Keyboard & Mouse: every setting and its default. `drift apply` writes them into
// ~/.config/drift/input-settings.lua (parts/input/apply.py), which hypr/drift/look.lua loads.
// The new ones default to Hyprland's own values, so they write nothing until they are changed.
var defaults = {
    // Empty: the system's layout (localectl, what the installer set), read by apply.py.
    kbLayout: [],
    kbModel: "",
    layoutSwitch: "altShift",
    compose: "off",
    // What Caps Lock does: caps, ctrl, escape.
    capsLock: "caps",
    repeatDelayMs: 600,
    repeatRate: 25,
    followMouse: 1,
    mouseSpeed: 0,
    accelProfile: "",
    noWarps: false,
    // Leaving the layout on the left comes back on the right, and the other way round (PointerWrap.qml).
    wrapPointer: false,
    leftHanded: false,
    mouseScrollPercent: 100,
    // Both mouse buttons at once click the middle (Hyprland's touchpad:middle_button_emulation, which
    // libinput applies to every pointer that has it).
    middleClickEmulation: false,
    touchpadSpeed: 0,
    naturalScroll: true,
    tapToClick: true,
    disableWhileTyping: true,
    twoFingerRightClick: false,
    touchpadScrollPercent: 100,
    // A touchscreen or pen tablet tied to one monitor: [{ device: Hyprland's name, monitor:
    // its description }]. Not listed: all monitors, Hyprland's own choice.
    touchOutputs: [],
    cursorTheme: "Bibata-Modern-Ice",
    cursorSize: 28,
};
