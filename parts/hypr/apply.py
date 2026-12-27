"""drift · Windows for `drift apply` (bin/drift_lib/apply.py): ~/.config/drift/hypr-settings.lua,
loaded by hypr/drift/look.lua. Only hl.config and the switches it returns (centring floating windows,
the basic and the more window keys bound by hypr/drift/binds.lua), nothing that runs. The defaults' copy for a
missing or broken file is hypr/drift/defaults.lua (`fallback`; running this file writes it again).
Keyboard, pointer and cursor are drift · Keyboard & Mouse's (parts/input/apply.py: input-settings.lua). The border and shadow colours
are palette roles (theming/colors.json, the same file `drift theme` writes; it runs `drift apply`
after it)."""
import json
import math
import re
from pathlib import Path

FILE = "hypr-settings.lua"

# drift · Appearance's "Reduce motion" arrives as c["reduceMotion"] and switches Hyprland's animations
# off; its "Corner rounding" (0..100) as c["cornerRounding"] rounds the windows' corners; its font
# names a window group's tabs; its motion style and speed time the windows' moves.
READS = ("reduceMotion", "cornerRounding", "driftStyle.font", "driftStyle.style", "driftStyle.speed")

# A window's corner at 100% "Corner rounding": the scales' radius M (kit/qs/scale.js), as a
# settings page's cards.
WINDOW_RADIUS = 14

# Hyprland's colours: option → palette role (in the palette's mode). A window group's border and
# its tabs (the group bar): the focused tab as a picked row of the surfaces, the others as a card.
ROLES = {"active_border": "outline", "inactive_border": "outline_variant", "shadow": "shadow",
         "group_active": "primary", "group_inactive": "outline_variant",
         "tab_active": "primary_container", "tab_inactive": "surface_container_high",
         "tab_text": "on_primary_container", "tab_text_inactive": "on_surface_variant"}
# A tab's corner at 100% "Corner rounding" (Hyprland allows up to 20).
TAB_RADIUS = 8
# The window shadow's alpha: soft, as the surfaces' DriftShadow.
SHADOW_ALPHA = "70"
PALETTE = Path(__file__).resolve().parents[2] / "theming/colors.json"


def colours(path=PALETTE):
    """{option: "rrggbb"} from the palette's roles."""
    data = json.loads(path.read_text())
    roles = data["colors"][data["mode"]]
    return {k: roles[r].lstrip("#").lower() for k, r in ROLES.items()}


# The ranges and choices: part.json `settings`, gaps and border with the wider `limit`
# a hand-written value may use.
LIMITS = {}


# Settings → Windows → Layout: Hyprland 0.56's tiled layouts. Hyprland takes an unknown name
# without a word and then tiles nothing, so only these are written.
LAYOUTS = ("dwindle", "master", "scrolling", "monocle")


def options(c):
    """The hl.config table for the checked values `c`, without the palette's colours."""
    return {
        "general": {"gaps_in": c["gapsIn"], "gaps_out": c["gapsOut"], "border_size": c["border"],
                    "layout": c["layout"] if c.get("layout") in LAYOUTS else "dwindle"},
        "decoration": {"rounding": round(WINDOW_RADIUS * c.get("cornerRounding", 100) / 100), "blur": {"enabled": c["blur"] > 0, "passes": max(1, c["blur"])}},
        "animations": {"enabled": c["animations"] and not c.get("reduceMotion", False)},
        # "Screens off" (More window keys) and any other DPMS off: a key or the mouse wakes them.
        "misc": {"key_press_enables_dpms": True, "mouse_move_enables_dpms": True},
        # A window group's tabs: filled, rounded as the windows, titles big enough to read.
        "group": {"groupbar": {"gradients": True, "height": 22, "font_size": 11, "indicator_height": 2,
                               "rounding": round(TAB_RADIUS * c.get("cornerRounding", 100) / 100),
                               "gradient_rounding": round(TAB_RADIUS * c.get("cornerRounding", 100) / 100)}},
    }


# Settings → Windows' "Workspace switch": the styles look.lua knows; another value is Drift's.
WORKSPACE_SWITCHES = ("drift", "rise", "glide", "classic", "sideways", "upDown", "slideFade", "fade", "off")


# The windows' moves: a window that moves or resizes (the bar's strip with "Make room", tiling,
# dragging), opens or closes runs on a spring timed by Appearance's motion style, so the bar's slide
# (the style's micro token, kit/motion/motion.js MICRO) and the windows making room read as one. The
# spring is critically damped (a window never grows past its size) and 99% of the way after
# WINDOW_LAND of the slide's time; closing takes WINDOW_OUT of that. "Fade" keeps Hyprland's curve.
MOTION = Path(__file__).resolve().parents[2] / "kit/motion/motion.js"
WINDOW_LAND = 0.5
WINDOW_OUT = 0.75
# Of a critically damped spring from rest, 1 - (1 + u) e^-u = 0.99 at u = 6.64 (u = sqrt(stiffness) * s).
SETTLED = 6.64


def micro(path=MOTION):
    """{style: ms} of motion.js MICRO, the bar's slide in each motion style."""
    block = re.search(r"var MICRO = \{(.*?)\n\};", path.read_text(), re.S).group(1)
    return {m[1]: int(m[2]) for m in re.finditer(r"(\w+): \{ dur: (\d+)", block)}


def spring(ms):
    """A critically damped spring (mass 1) that is 99% of the way after `ms`."""
    stiffness = round((SETTLED * 1000 / ms) ** 2)
    return {"stiffness": stiffness, "dampening": math.ceil(2 * math.sqrt(stiffness))}


def window_spring(c):
    """The springs of moving (and opening) and closing windows for the motion style, or False for
    Hyprland's curve ("Fade", a style it does not know)."""
    times = micro()
    style = c.get("driftStyle.style")
    if style == "fade" or style not in times:
        return False
    # motion.js speed(): 200% halves the times, kept within 25%..400%.
    speed = c.get("driftStyle.speed")
    speed = min(4, max(0.25, speed / 100)) if isinstance(speed, (int, float)) and speed > 0 else 1
    ms = times[style] / speed * WINDOW_LAND
    return {"move": spring(ms), "out": spring(ms * WINDOW_OUT)}


def switches(c):
    """What the file returns for the module (look.lua: the centring rule, the workspace switch and
    the windows' springs; binds.lua: the keys)."""
    ws = c.get("workspaceSwitch")
    return {"basic_keys": c["basicKeys"], "more_keys": c["moreKeys"], "center_floating": c["centerFloating"],
            "workspace_switch": ws if ws in WORKSPACE_SWITCHES else "drift", "window_spring": window_spring(c)}


def generate(c, lua):
    """The file for the checked values `c`; `lua(value)` writes a Lua literal or table."""
    col = colours()
    config = options(c)
    config["general"]["col"] = {"active_border": f"rgb({col['active_border']})", "inactive_border": f"rgb({col['inactive_border']})"}
    config["decoration"]["shadow"] = {"color": f"rgba({col['shadow']}{SHADOW_ALPHA})"}
    config["group"]["col"] = {"border_active": f"rgb({col['group_active']})", "border_inactive": f"rgb({col['group_inactive']})"}
    bar = config["group"]["groupbar"]
    bar["col"] = {"active": f"rgb({col['tab_active']})", "inactive": f"rgb({col['tab_inactive']})"}
    bar["text_color"] = f"rgb({col['tab_text']})"
    bar["text_color_inactive"] = f"rgb({col['tab_text_inactive']})"
    if isinstance(c.get("driftStyle.font"), str) and c["driftStyle.font"].strip():
        bar["font_family"] = c["driftStyle.font"].strip()
    return "\nhl.config(" + lua(config) + ")\n\nreturn " + lua(switches(c)) + "\n"


FALLBACK = "hypr/drift/defaults.lua"
FALLBACK_HEADER = """-- generated from parts/hypr/defaults.js, do not edit: `python3 parts/hypr/apply.py` writes it again.
-- What hypr/drift/look.lua lays down before ~/.config/drift/hypr-settings.lua, so a missing or broken
-- file leaves Drift's defaults (not Hyprland's) and the basic window keys on. tests/unit/test_hypr.py
-- holds it equal to defaults.js.
"""


def fallback(defaults, lua):
    """hypr/drift/defaults.lua for the defaults: the options and the switches, no colours (the
    palette is the machine's); the windows' springs for Appearance's default motion."""
    from drift_lib.registry import read_defaults
    style = read_defaults(Path(__file__).resolve().parents[1] / "style/defaults.js")[0]
    c = dict(defaults, reduceMotion=False, cornerRounding=100, **{"driftStyle.style": style["style"], "driftStyle.speed": style["speed"]})
    return FALLBACK_HEADER + "\nreturn " + lua({"config": options(c), **switches(c)}) + "\n"


def live(c, changed, run):
    """In the running session: Hyprland reloads on its own when a file it required changes; the
    reload makes sure."""
    return [run(["hyprctl", "reload"])] if changed else []


if __name__ == "__main__":
    import sys
    repo = Path(__file__).resolve().parents[2]
    sys.path.insert(0, str(repo / "bin"))
    from drift_lib.apply import lua
    from drift_lib.registry import read_defaults
    (repo / FALLBACK).write_text(fallback(read_defaults(Path(__file__).with_name("defaults.js"))[0], lua))
