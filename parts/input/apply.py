"""drift · Keyboard & Mouse for `drift apply` (bin/drift_lib/apply.py): ~/.config/drift/input-settings.lua,
loaded by hypr/drift/look.lua. Only hl.config and hl.env, and a table it returns for look.lua: the
touchpad speed, which Hyprland takes only per device (look.lua finds the touchpads), and the monitor
a touchscreen or tablet belongs to."""
import re

FILE = "input-settings.lua"

# The layout switch and Compose choices as XKB options.
SWITCH = {"altShift": "grp:alt_shift_toggle", "ctrlShift": "grp:ctrl_shift_toggle", "shifts": "grp:shifts_toggle"}
COMPOSE = {"off": None, "ralt": "compose:ralt", "rctrl": "compose:rctrl", "menu": "compose:menu", "caps": "compose:caps"}
# What Caps Lock does; left out while Compose is on Caps Lock.
CAPS = {"caps": None, "ctrl": "ctrl:nocaps", "escape": "caps:escape"}
# Hyprland's own values: a key at its value is left out, so the file only grows with what was changed.
HYPRLAND = {"repeatDelayMs": 600, "repeatRate": 25, "followMouse": 1, "mouseSpeed": 0,
            "leftHanded": False, "mouseScrollPercent": 100, "touchpadScrollPercent": 100,
            "disableWhileTyping": True, "twoFingerRightClick": False, "middleClickEmulation": False}
# A value outside these falls back to its default: numbers (min, max), text a pattern. The keys
# the page offers have their ranges and choices in part.json `settings`.
LIMITS = {
    # XKB names: "de", "us,de", "de(nodeadkeys)"; empty = XKB's own default.
    "kbLayout": re.compile(r"^[A-Za-z0-9_,()+:-]*$"),
    "kbModel": re.compile(r"^[A-Za-z0-9_-]*$"),
    "cursorTheme": re.compile(r"^[A-Za-z0-9_.+ -]*$"),
}


def layouts(picked):
    """[(layout, variant)] of ["de", "us(intl)"] (or the text "de,us(intl)" of older versions and of
    system_layout); empty parts left out."""
    from drift_lib.helpers import as_list
    out = []
    for part in as_list(picked):
        m = re.fullmatch(r"([^()]+)(?:\(([^()]*)\))?", part.strip())
        if m:
            out.append((m.group(1), m.group(2) or ""))
    return out


def system_layout(status=None):
    """The system's keyboard layout as kbLayout writes it ("de", "us(intl)", "de,us"): `localectl
    status`'s X11 Layout and Variant, "us" when it names none."""
    if status is None:
        import subprocess
        try:
            status = subprocess.run(["localectl", "status"], capture_output=True, text=True, timeout=5).stdout
        except (OSError, subprocess.SubprocessError):
            status = ""
    found = dict(re.findall(r"^\s*X11 (Layout|Variant):\s*(\S+)\s*$", status, re.M))
    names = [l for l in found.get("Layout", "").split(",") if l]
    variants = found.get("Variant", "").split(",")
    if not names or not LIMITS["kbLayout"].match(",".join(names + variants)):
        return "us"
    return ",".join(f"{l}({variants[i]})" if i < len(variants) and variants[i] else l for i, l in enumerate(names))


def generate(c, lua):
    """The file for the checked values `c`; `lua(value)` writes a Lua literal or table. No layout
    chosen: the system's."""
    picked = layouts(c["kbLayout"] or system_layout())
    keyboard = {"kb_layout": ",".join(l for l, _ in picked)}
    if any(v for _, v in picked):
        keyboard["kb_variant"] = ",".join(v for _, v in picked)
    if c["kbModel"]:
        keyboard["kb_model"] = c["kbModel"]
    caps = CAPS[c["capsLock"]] if c["compose"] != "caps" else None
    options = [o for o in (SWITCH[c["layoutSwitch"]] if len(picked) > 1 else None, COMPOSE[c["compose"]], caps) if o]
    if options:
        keyboard["kb_options"] = ",".join(options)
    if c["repeatDelayMs"] != HYPRLAND["repeatDelayMs"]:
        keyboard["repeat_delay"] = c["repeatDelayMs"]
    if c["repeatRate"] != HYPRLAND["repeatRate"]:
        keyboard["repeat_rate"] = c["repeatRate"]
    pointer = {}
    if c["followMouse"] != HYPRLAND["followMouse"]:
        pointer["follow_mouse"] = c["followMouse"]
    if c["accelProfile"]:
        pointer["accel_profile"] = c["accelProfile"]
    if c["mouseSpeed"] != HYPRLAND["mouseSpeed"]:
        pointer["sensitivity"] = c["mouseSpeed"] / 10
    # Each only when it differs from Hyprland's own value.
    if c["leftHanded"] != HYPRLAND["leftHanded"]:
        pointer["left_handed"] = c["leftHanded"]
    if c["mouseScrollPercent"] != HYPRLAND["mouseScrollPercent"]:
        pointer["scroll_factor"] = c["mouseScrollPercent"] / 100
    touchpad = {"natural_scroll": c["naturalScroll"], "tap_to_click": c["tapToClick"]}
    for key, option in (("disableWhileTyping", "disable_while_typing"), ("twoFingerRightClick", "clickfinger_behavior"),
                        ("middleClickEmulation", "middle_button_emulation")):
        if c[key] != HYPRLAND[key]:
            touchpad[option] = c[key]
    if c["touchpadScrollPercent"] != HYPRLAND["touchpadScrollPercent"]:
        touchpad["scroll_factor"] = c["touchpadScrollPercent"] / 100
    config = {"input": {**keyboard, **pointer, "touchpad": touchpad}}
    if c["noWarps"]:
        config["cursor"] = {"no_warps": True}
    out = "\nhl.config(" + lua(config) + ")\n\n"
    # Hyprland draws its own cursor from HYPRCURSOR_*, apps read XCURSOR_*: both, or the two differ.
    # A name without a hyprcursor version makes Hyprland fall back to the XCursor theme.
    for name, v in (("XCURSOR_THEME", c["cursorTheme"]), ("XCURSOR_SIZE", str(c["cursorSize"])),
                    ("HYPRCURSOR_THEME", c["cursorTheme"]), ("HYPRCURSOR_SIZE", str(c["cursorSize"]))):
        out += f"hl.env({lua(name)}, {lua(v)}, true)\n"
    back = {}
    # The touchpad keeps its own speed: once either speed is changed, the mouse's must not move it.
    if c["touchpadSpeed"] or c["mouseSpeed"]:
        back["touchpad_sensitivity"] = c["touchpadSpeed"] / 10
    outputs = touch_outputs(c.get("touchOutputs"))
    if outputs:
        back["devices"] = outputs
    if back:
        out += "\nreturn " + lua(back) + "\n"
    return out


# Hyprland's device names: lower case, dashes for spaces; a monitor description is plain text.
DEVICE = re.compile(r"^[A-Za-z0-9_.:-]+$")
MONITOR = re.compile(r"^[^\x00-\x1f\"\\]+$")


def touch_outputs(picked):
    """[{name, output}] for look.lua's hl.device of the touchOutputs list: a device by
    Hyprland's name, its monitor by description. A broken entry is left out, one per device."""
    out, seen = [], set()
    for e in picked if isinstance(picked, list) else []:
        if not isinstance(e, dict):
            continue
        name, desc = e.get("device"), e.get("monitor")
        if not (isinstance(name, str) and DEVICE.match(name) and isinstance(desc, str) and MONITOR.match(desc)):
            continue
        if name not in seen:
            seen.add(name)
            out.append({"name": name, "output": "desc:" + desc})
    return out


ICON_DIRS = ("~/.icons", "~/.local/share/icons", "/usr/local/share/icons", "/usr/share/icons")


def theme_missing(theme, dirs=ICON_DIRS):
    """True when no icon directory has a cursor theme of that name (the empty name is the default one)."""
    import os
    return bool(theme) and not any(os.path.isdir(os.path.join(os.path.expanduser(d), theme, "cursors")) for d in dirs)


def live(c, changed, run):
    """In the running session: Hyprland reloads on its own when a file it required changes; the
    reload makes sure. The cursor env is for apps started from now on, setcursor for the session,
    gsettings for GTK apps, the GTK file picker and Flatpaks (bin/drift_lib/theme.py `desktop`)."""
    from drift_lib.theme import desktop
    out = []
    if changed:
        out.append(run(["hyprctl", "reload"]))
    out.append(run(["hyprctl", "setcursor", c["cursorTheme"], str(c["cursorSize"])]))
    return out + desktop(cursor=c["cursorTheme"], size=c["cursorSize"])
