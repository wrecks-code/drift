"""Window Rules for `drift apply` (bin/drift_lib/apply.py): ~/.config/drift/rules-settings.lua, read by
hypr/drift/rules.lua after Drift's own rules.

`rules` is a list, which `LIMITS` can't check: every entry is checked here (`checked`). The file is data
only, a Lua list of hl.window_rule tables; rules.lua passes on only the fields it knows. A stored rule
that can't be used (settings.json edited by hand: the page stores none) keeps the whole file of the last
apply, so no rule of the user's disappears with it; the page names it at its top (rules.js `problem`)."""
import json
import re

FILE = "rules-settings.lua"
LIMITS = {}

# An app's window class as Hyprland lists it (hyprctl clients): no control characters, no quotes.
APP = re.compile(r"""^[^\x00-\x1f\x7f"'\\]{1,120}$""")
# Part of a window's title; empty: any title.
TITLE = re.compile(r"""^[^\x00-\x1f\x7f"'\\]{0,120}$""")
# A workspace as Settings → Keys takes one: a number, or a name from the Workspaces page.
WORKSPACE = re.compile(r"^[\w.+-]{0,32}$")
# A monitor by its description, as hyprctl monitors shows it ("" any).
MONITOR = re.compile(r"""^[^\x00-\x1f\x7f"'\\]{0,200}$""")
PLACES = ("", "float", "tile")
# "Size" of a floating window: a share of its monitor (rules.js SIZES has the labels).
SIZES = {"": None, "small": 0.4, "medium": 0.6, "large": 0.8}
SWITCHES = ("center", "pin", "opaque")


def problem(r):
    """Why the stored rule `r` can't be used, "" if it can. The same checks as rules.js `problem`."""
    if not isinstance(r, dict):
        return "is no rule"
    if not isinstance(r.get("app"), str) or not APP.match(r["app"].strip()):
        return "has no usable app"
    for key, rule in (("title", TITLE), ("workspace", WORKSPACE), ("monitor", MONITOR)):
        if not isinstance(r.get(key, ""), str) or not rule.match(r.get(key, "").strip()):
            return f"has no usable {key}"
    if r.get("place", "") not in PLACES:
        return "has no usable float or tile"
    if r.get("size", "") not in SIZES:
        return "has no usable size"
    if any(not isinstance(r.get(k, False), bool) for k in SWITCHES):
        return "has a switch that is neither on nor off"
    if not effects(r):
        return "does nothing"
    return ""


def effects(r):
    """The hl.window_rule effects of a usable rule `r`, without its match."""
    out = {}
    if r.get("place") in ("float", "tile"):
        out[r["place"]] = True
    floats = r.get("place") == "float"
    share = SIZES.get(r.get("size", ""))
    if floats and share:
        out["size"] = f"monitor_w*{share} monitor_h*{share}"
    if floats and r.get("center"):
        out["center"] = True
    ws = r.get("workspace", "").strip()
    if ws:
        out["workspace"] = ws if ws.isdigit() else "name:" + ws
    mon = r.get("monitor", "").strip()
    if mon:
        out["monitor"] = "desc:" + mon
    for k in ("pin", "opaque"):
        if r.get(k):
            out[k] = True
    return out


# What a regular expression (Hyprland's RE2) reads as other than itself.
SPECIAL = re.compile(r"([.^$|?*+()\[\]{}\\/-])")


def escape(text):
    """`text` as a regular expression that matches it literally (only the special characters get a
    backslash: RE2 refuses one before a letter or a space)."""
    return SPECIAL.sub(r"\\\1", text)


def match(r):
    """The window a rule is for: its class exactly, and the title containing the text if there is one."""
    m = {"class": "^" + escape(r["app"].strip()) + "$"}
    title = r.get("title", "").strip()
    if title:
        m["title"] = ".*" + escape(title) + ".*"
    return m


def checked(raw):
    """([hl.window_rule table], [problem]) of the stored list."""
    out, problems = [], []
    for n, r in enumerate(raw if isinstance(raw, list) else []):
        why = problem(r)
        if why:
            problems.append(f"driftRules.rules[{n}]: {json.dumps(r)} {why}")
            continue
        out.append({"match": match(r), **effects(r)})
    return out, problems


def text(rules, lua):
    """The file of the checked tables `rules`."""
    out = ["", "return {"]
    for r in rules:
        out.append("\t" + lua(r, 2) + ",")
    out += ["}", ""]
    return "\n".join(out)


def generate(c, lua):
    """The file for the checked values `c`; `lua(value)` writes a Lua literal or table. A rule that
    can't be used keeps the file of the last apply (WARN); without one, the rest are written."""
    from drift_lib.common import report
    from drift_lib.paths import DRIFT_CONFIG
    rules, problems = checked(c["rules"])
    last = DRIFT_CONFIG / FILE
    for p in problems:
        report("WARN", p + (": the rules of the last apply stay" if last.is_file() else ": left out"))
    if problems and last.is_file():
        return last.read_text().partition("\n")[2]  # without its header: drift apply writes that
    return text(rules, lua)


def live(c, changed, run):
    """In the running session: Hyprland reloads on its own when a file it required changes; the
    reload makes sure. A rule applies to windows that open after it."""
    return [run(["hyprctl", "reload"])] if changed else []
