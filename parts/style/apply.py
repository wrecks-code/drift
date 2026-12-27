"""Appearance for `drift apply` (bin/drift_lib/apply.py): lock-style.conf, the fonts and corner
rounding as hyprlang variables for the two programs that read hyprlang: the lock screen
(config/hyprlock.conf) and Hyprland's own dialogs (the hyprtoolkit.conf `drift theme` writes) source
it. Both read it each time they start, so nothing has to be reloaded. The lock screen's motion
 is variables too, `$drift_lock_*`: config/hyprlock.conf's `animations {}` block reads them
(the block itself can't be here, hyprtoolkit would not take it). The password field's corner is
`$drift_rounding` (a pill at 100%); its shape is fixed since the surface styles went.

In the running session `live` also hands the two fonts and the text size to GTK and Qt apps (gsettings, qt5ct/qt6ct:
bin/drift_lib/theme.py `desktop`); `drift theme` does the same from the last applied values."""
import re
from pathlib import Path

FILE = "lock-style.conf"

# A font goes into a hyprlang line: no `#` (comment) or `$` (variable).
FONT = re.compile(r"^[A-Za-z0-9 ._-]+$")
LIMITS = {
    "font": FONT,
    "monoFont": FONT,
    "textSize": re.compile(r"^(small|normal|large|larger)$"),
}

# Half the password field's height: 100% = fully round ends.
FIELD_RADIUS = 26
# Hyprland's dialogs at 100%: their large corners are radius M (as Hyprland's window corners,
# parts/hypr/apply.py), the small ones radius S (kit/qs/scale.js).
DIALOG_RADIUS = {"large": 14, "small": 8}


# The motion styles (kit/motion/motion.js), read from there so the lock screen moves as Drift does.
MOTION = Path(__file__).resolve().parents[2] / "kit/motion/motion.js"
CURVE = r"(?:spring: \[[\d., ]+\]|dur: \d+, bez: \[([\d., -]+)\])"


def motion_table(path=MOTION):
    """({style: {in, out: bezier or None for a spring, fadeIn, fadeOut}}, {style: (ms, bezier)}, the
    default style) of motion.js STYLES, MICRO and DEFAULTS."""
    text = path.read_text()
    block = lambda name: re.search(rf"var {name} = \{{(.*?)\n\}};", text, re.S).group(1)
    nums = lambda b: [float(x) for x in b.split(",")] if b else None
    styles = {m[1]: {"in": nums(m[2]), "out": nums(m[3]), "fadeIn": int(m[4]), "fadeOut": int(m[5])}
              for m in re.finditer(rf"(\w+): \{{ in: \{{ {CURVE} \}}, out: \{{ {CURVE} \}}, fadeIn: (\d+), fadeOut: (\d+)", block("STYLES"))}
    micro = {m[1]: (int(m[2]), nums(m[3])) for m in re.finditer(r"(\w+): \{ dur: (\d+), bez: \[([\d., -]+)\]", block("MICRO"))}
    default = re.search(r'var DEFAULTS = \{ style: "(\w+)"', text)[1]
    return styles, micro, default


def lock_motion(c):
    """The lock screen's animation variables for the motion style, the speed and "Reduce motion":
    it fades in and out in the style's fade times on its curve (a spring style: its micro curve, held
    under 1 so the screen never overshoots), the password field's own changes take the micro token,
    and "Reduce motion" switches hyprlock's animations off."""
    styles, micro, default = motion_table()
    name = c.get("style") if c.get("style") in styles else default
    st, (micro_ms, micro_bez) = styles[name], micro[name]
    # motion.js speed(): 200% halves the times, kept within 25%..400%; garbage is 100%.
    speed = c.get("speed")
    speed = min(4, max(0.25, speed / 100)) if isinstance(speed, (int, float)) and speed > 0 else 1
    calm = [micro_bez[0], min(1, micro_bez[1]), micro_bez[2], min(1, micro_bez[3])]
    curve = lambda b: ", ".join(f"{x:g}" for x in (b or calm))
    # hyprlock's speed is in tenths of a second.
    ds = lambda ms: f"{max(0.1, round(ms / speed / 100, 1)):g}"
    return [f"$drift_lock_motion = {'false' if c.get('reduceMotion') else 'true'}",
            f"$drift_lock_in = {ds(st['fadeIn'])}",
            f"$drift_lock_in_curve = {curve(st['in'])}",
            f"$drift_lock_out = {ds(st['fadeOut'])}",
            f"$drift_lock_out_curve = {curve(st['out'])}",
            f"$drift_lock_micro = {ds(micro_ms)}",
            f"$drift_lock_micro_curve = {curve(calm)}"]


def lock_field(c):
    """The password field's corner: half its height (52 px, config/hyprlock.conf) times the rounding."""
    return f"$drift_rounding = {round(FIELD_RADIUS * c['cornerRounding'] / 100)}"


def generate(c, lua):
    lines = [f"$drift_font = {c['font']}", lock_field(c), f"$drift_mono_font = {c['monoFont']}"]
    scale = c["cornerRounding"] / 100
    lines += [f"$drift_rounding_{k} = {round(v * scale)}" for k, v in DIALOG_RADIUS.items()]
    lines += lock_motion(c)
    return "\n".join(lines) + "\n"


def live(c, changed, run):
    """GTK and Qt apps get the fonts and the text size (theme.py `desktop`)."""
    from drift_lib.theme import desktop
    return desktop(font=c["font"], mono=c["monoFont"], text=c.get("textSize"))
