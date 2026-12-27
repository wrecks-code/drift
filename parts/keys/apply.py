"""Keys for `drift apply` (bin/drift_lib/apply.py): ~/.config/drift/keys-settings.lua, read by
hypr/drift/keys.lua.

`binds` is a list, which `LIMITS` can't check: every entry is checked here. One with a key, an action
or an argument Hyprland can't take is left out (a WARN names it); the rest keep their order. The key
is written in one spelling ("SUPER + SHIFT + B"), so the page, `drift keys` and Hyprland agree on it."""
import json
import os
import re
from pathlib import Path

FILE = "keys-settings.lua"
LIMITS = {}

# Modifiers in the order they are written; CONTROL is CTRL.
MODS = ("SUPER", "SHIFT", "CTRL", "ALT")
# A key: a keysym name (Q, F1, Return, XF86AudioPlay, comma), a keycode (code:172) or the wheel.
KEY = re.compile(r"^(?:[A-Za-z0-9_]{1,40}|code:\d{1,3}|mouse_(?:up|down|left|right))$")
# Action id -> what its argument is (None: it has none). The same ids as hypr/drift/keys.lua and
# keys.js `actions` (tests/unit/test_keys.py holds them equal).
TEXT = re.compile(r"^[^\x00-\x1f\x7f]{1,500}$")
ACTIONS = {
    "command": TEXT,
    "app": re.compile(r"^[\w.+-]{1,120}$"),
    # "<app id>:<shortcut id>" as `hyprctl globalshortcuts` lists it; not one of Drift's own.
    "appShortcut": re.compile(r"^(?!drift)[^\x00-\x1f\x7f:]{1,200}:[^\x00-\x1f\x7f]{1,300}$"),
    "launcher": None, "overview": None, "clipboard": None, "power": None, "notifications": None,
    "settings": None, "lock": None,
    "close": None, "float": None, "fullscreen": None, "maximize": None, "pin": None,
    "scratchpad": None, "moveToScratchpad": None,
    "workspace": re.compile(r"^[\w.+-]{1,32}$"), "moveToWorkspace": re.compile(r"^[\w.+-]{1,32}$"),
    "none": None,
}
DESCRIPTION = re.compile(r"^[^\x00-\x1f\x7f]{0,120}$")
# Each action's kind and name, from keys.js `actions` (one list for the page and this file).
KINDS = {m[0]: (m[1], m[2]) for m in re.findall(r'\{ id: "(\w+)", kind: "(\w+)", name: "([^"]+)"',
                                                Path(__file__).with_name("keys.js").read_text())}


def app_name(desktop_id):
    """The Name= of the desktop entry `desktop_id` in the XDG data dirs; the id itself if none is found."""
    from drift_lib.paths import DATA_HOME
    home = str(DATA_HOME)
    data = os.environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share"  # the XDG spec's default
    for d in [home] + data.split(":"):
        f = Path(d or ".") / "applications" / f"{desktop_id}.desktop"
        try:
            lines = f.read_text(errors="replace").splitlines() if d and f.is_file() else []
        except OSError:
            continue
        group = ""
        for line in lines:
            if line.startswith("["):
                group = line.strip()
            elif group == "[Desktop Entry]" and line.startswith("Name="):
                return line[5:].strip() or desktop_id
    return desktop_id


def shortcut_description(shortcut):
    """The description the app gave its shortcut (`hyprctl globalshortcuts -j`), else "<app> shortcut
    <id>" (keys.js `shortcutName`): Hyprland may not run, or the app not yet."""
    import subprocess
    try:
        r = subprocess.run(["hyprctl", "globalshortcuts", "-j"], capture_output=True, text=True, timeout=5)
        for s in json.loads(r.stdout) if r.returncode == 0 else []:
            if isinstance(s, dict) and s.get("name") == shortcut and s.get("description"):
                return str(s["description"])[:120]
    except (OSError, ValueError, subprocess.TimeoutExpired):
        pass
    app, _, name = shortcut.partition(":")
    return f"{app} shortcut {name}"


def describe(action, arg):
    """What a key does, in words, for one stored without a description: keys.js `describe`, which
    the page shows as the description field's placeholder."""
    kind, name = KINDS.get(action, ("", ""))
    if action == "app":
        return app_name(arg)
    if action == "appShortcut":
        return shortcut_description(arg)
    if action == "command":
        return "run " + arg
    if action == "none" or not kind:
        return ""
    if action == "scratchpad":
        return "show the scratchpad"
    if action == "moveToScratchpad":
        return "move window to the scratchpad"
    if kind == "Window":
        return name.lower() + " window"
    if kind == "Workspace":
        return ("workspace " if action == "workspace" else "window to workspace ") + arg
    return name.lower()


def key_spec(text):
    """"super+shift + b" -> "SUPER + SHIFT + B" (a letter upper case, as Hyprland lists it); None if
    it is no key Hyprland can bind."""
    if not isinstance(text, str):
        return None
    parts = [p.strip() for p in text.split("+")]
    if len(parts) > 1 and parts[-1] == "" and parts[-2] == "":
        return None
    mods, key = set(), None
    for p in parts:
        up = p.upper()
        up = "CTRL" if up == "CONTROL" else up
        if up in MODS and up not in mods:
            mods.add(up)
        elif key is None and KEY.match(p):
            key = p.upper() if len(p) == 1 else p
        else:
            return None
    if key is None:
        return None
    return " + ".join([m for m in MODS if m in mods] + [key])


def checked(raw):
    """([{key, action, arg, description}], [problem]): each entry usable, the ones left out named; a
    key listed twice keeps its first. An empty description becomes what the key does (`describe`)."""
    out, seen, problems = [], set(), []
    for n, b in enumerate(raw if isinstance(raw, list) else []):
        key = key_spec(b.get("key")) if isinstance(b, dict) else None
        action = b.get("action") if isinstance(b, dict) else None
        if key is None or action not in ACTIONS:
            problems.append(f"driftKeys.binds[{n}]: {json.dumps(b)} has no usable key or action: left out")
            continue
        arg = b.get("arg", "")
        arg = arg.strip() if isinstance(arg, str) else ""
        if action == "app":
            arg = arg.removesuffix(".desktop")
        rule = ACTIONS[action]
        if rule is None:
            arg = ""
        elif not rule.match(arg):
            problems.append(f"driftKeys.binds[{n}] ({key}): {json.dumps(arg)} is no usable {action}: left out")
            continue
        description = b.get("description", "")
        description = description.strip() if isinstance(description, str) and DESCRIPTION.match(description) else ""
        # Only what the user typed is stored; an empty one follows the action.
        description = description or describe(action, arg)
        if key.lower() in seen:
            problems.append(f"driftKeys.binds[{n}]: {key} is listed twice: the first one is kept")
            continue
        seen.add(key.lower())
        out.append({"key": key, "action": action, "arg": arg, "description": description})
    return out, problems


def generate(c, lua):
    """The file for the checked values `c`; `lua(value)` writes a Lua literal."""
    from drift_lib.common import report
    binds, problems = checked(c["binds"])
    for p in problems:
        report("WARN", p)
    out = ["", "return {"]
    for b in binds:
        out.append("\t{ " + ", ".join(f"{k} = {lua(b[k])}" for k in ("key", "action", "arg", "description")) + " },")
    out += ["}", ""]
    return "\n".join(out)


def live(c, changed, run):
    """In the running session: Hyprland reloads on its own when a file it required changes; the
    reload makes sure."""
    return [run(["hyprctl", "reload"])] if changed else []
