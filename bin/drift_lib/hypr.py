"""The Hyprland module (hypr/drift.lua, linked into ~/.config/hypr): is the config loading it, which
options does it set, and holding Hyprland's autoreload while its files are swapped (`hold`, `release`)."""
import json
import os
import subprocess

from . import helpers
from .paths import HYPR


def required():
    """Every module name hyprland.lua pulls in, directly or through the files it requires."""
    return helpers.required(HYPR)


def included():
    return helpers.loads_drift(HYPR)


# The Hyprland options Drift writes (hypr-settings.lua, input-settings.lua) and the setting behind
# each: (settings id, key). A later file of the user's config that sets one wins over Drift, and the
# settings page shows a value Hyprland doesn't run.
OPTIONS = {
    "general:gaps_in": ("driftHypr", "gapsIn"),
    "general:gaps_out": ("driftHypr", "gapsOut"),
    "general:border_size": ("driftHypr", "border"),
    "decoration:rounding": ("driftStyle", "cornerRounding"),
    "decoration:blur:enabled": ("driftHypr", "blur"),
    "decoration:blur:passes": ("driftHypr", "blur"),
    "animations:enabled": ("driftHypr", "animations"),
    "input:kb_layout": ("driftInput", "kbLayout"),
    "input:kb_variant": ("driftInput", "kbLayout"),
    "input:kb_model": ("driftInput", "kbModel"),
    "input:kb_options": ("driftInput", "layoutSwitch / compose / capsLock"),
    "input:repeat_delay": ("driftInput", "repeatDelayMs"),
    "input:repeat_rate": ("driftInput", "repeatRate"),
    "input:follow_mouse": ("driftInput", "followMouse"),
    "input:accel_profile": ("driftInput", "accelProfile"),
    "input:sensitivity": ("driftInput", "mouseSpeed"),
    "input:touchpad:natural_scroll": ("driftInput", "naturalScroll"),
    "input:touchpad:tap_to_click": ("driftInput", "tapToClick"),
    "input:left_handed": ("driftInput", "leftHanded"),
    "input:scroll_factor": ("driftInput", "mouseScrollPercent"),
    "input:touchpad:scroll_factor": ("driftInput", "touchpadScrollPercent"),
    "input:touchpad:disable_while_typing": ("driftInput", "disableWhileTyping"),
    "input:touchpad:clickfinger_behavior": ("driftInput", "twoFingerRightClick"),
    "input:touchpad:middle_button_emulation": ("driftInput", "middleClickEmulation"),
    "cursor:no_warps": ("driftInput", "noWarps"),
}
# Options Drift leaves out while its setting is at Hyprland's own value: the page then shows that
# value, so another one is an override too. The rest (kb_variant, kb_model, kb_options) left out
# means Drift has no say, and the user's own value is not one.
UNWRITTEN = {
    "input:repeat_delay": 600,
    "input:repeat_rate": 25,
    "input:follow_mouse": 1,
    "input:sensitivity": 0.0,
    "input:accel_profile": "",
    "cursor:no_warps": False,
    "input:left_handed": False,
    "input:scroll_factor": 1.0,
    "input:touchpad:scroll_factor": 1.0,
    "input:touchpad:disable_while_typing": True,
    "input:touchpad:clickfinger_behavior": False,
    "input:touchpad:middle_button_emulation": False,
}


def flatten(config, prefix=""):
    """{"general:gaps_in": 12, …} of an hl.config table."""
    out = {}
    for k, v in config.items():
        if isinstance(v, dict):
            out.update(flatten(v, f"{prefix}{k}:"))
        else:
            out[f"{prefix}{k}"] = v
    return out


def wanted(configs):
    """{option: value} Drift sets, from the tables its files pass to hl.config: the written ones
    plus the left-out ones at Hyprland's value. Options outside OPTIONS (none today) are not compared."""
    flat = {}
    for c in configs:
        flat.update(flatten(c))
    out = {o: v for o, v in flat.items() if o in OPTIONS}
    for o, v in UNWRITTEN.items():
        out.setdefault(o, v)
    return out


def running(answer):
    """The value in `hyprctl -j getoption` output, as Python: int, float, bool, str ("" for
    [[EMPTY]]), a gaps value ("12 12 12 12") as a list of ints; None for a form it doesn't know."""
    for kind in ("int", "float", "bool"):
        if kind in answer:
            return answer[kind]
    if "str" in answer:
        return "" if answer["str"] == "[[EMPTY]]" else answer["str"]
    if "css" in answer:
        try:
            return [int(x) for x in str(answer["css"]).split()]
        except ValueError:
            return None
    return None


def same(want, got):
    """Whether Hyprland runs the value Drift wrote, whatever form it reports it in: a boolean as 0/1,
    a number as float, one gap as four. None (unknown form) counts as the same: no false warning."""
    if got is None:
        return True
    if isinstance(got, list):
        return bool(got) and all(same(want, g) for g in got)
    if isinstance(want, str) or isinstance(got, str):
        return str(want) == str(got)
    try:
        return abs(float(want) - float(got)) < 1e-4
    except (TypeError, ValueError):
        return False


def overridden(want, getoption):
    """[(option, Drift's value, Hyprland's value)] that differ. `getoption(option)`: the parsed
    `hyprctl -j getoption` answer, None when Hyprland doesn't know it (not compared)."""
    out = []
    for o, v in want.items():
        answer = getoption(o)
        if not isinstance(answer, dict):
            continue
        got = running(answer)
        if not same(v, got):
            out.append((o, v, got))
    return out


# While files Hyprland loads are swapped: git writes a changed file as unlink + create, and
# Hyprland's autoreload, firing in between, found hypr/drift.lua missing ("module 'drift' not
# found") and ran on its own defaults (US keyboard, no gaps) until a reload by hand; the file
# coming back did not reload it again.
HOLD = "hl.config({ misc = { disable_autoreload = true } })"


def hyprctl(*args):
    """(exit code, output) of hyprctl; (1, "") where there is none to ask."""
    try:
        r = subprocess.run(["hyprctl", *args], capture_output=True, text=True, timeout=10)
        return r.returncode, r.stdout
    except (OSError, subprocess.TimeoutExpired):
        return 1, ""


def hold():
    """Before swapping files Hyprland loads: its autoreload off. True when a Hyprland runs here
    (and so needs `release` after). The value is not set back by hand: the reload in `release`
    runs the whole config again, which sets it to what the config says."""
    if not os.environ.get("HYPRLAND_INSTANCE_SIGNATURE"):
        return False
    hyprctl("eval", HOLD)
    return True


def config_errors():
    """Hyprland's config errors as one line each ([] none, None when it does not answer)."""
    code, out = hyprctl("-j", "configerrors")
    try:
        errors = json.loads(out) if code == 0 else None
    except ValueError:
        return None
    if not isinstance(errors, list):
        return None if errors is None else []
    return [e.strip() for e in errors if isinstance(e, str) and e.strip()]


def release():
    """After the swap: one reload of the whole config. "" when it loaded cleanly, else what went wrong."""
    code, out = hyprctl("reload")
    if code != 0:
        return "`hyprctl reload` failed: " + (out.strip()[:200] or f"exit {code}")
    errors = config_errors()
    if errors:
        text = " ".join(errors)
        return "config errors after the reload: " + (text if len(text) <= 300 else text[:140] + " … " + text[-150:]) \
            + " (`hyprctl configerrors`)"
    return ""
