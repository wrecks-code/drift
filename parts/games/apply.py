"""drift · Games for `drift apply` (bin/drift_lib/apply.py): ~/.config/drift/games-settings.lua, read
by hypr/drift/games.lua. While `enabled` is false the module does nothing.
wine-tray: there while `enabled` and `wineTray` are on; drift-xembedsniproxy.service runs only then
(its condition), and `units` starts or stops it on every apply.
achievements-on: what a part that is gone (Achievements) left in the folder; always removed."""
import re

FILES = ("games-settings.lua", "wine-tray", "achievements-on")

# A monitor description as Hyprland shows it, or the start of one; empty: the focused monitor.
LIMITS = {
    "monitor": re.compile(r'^(desc:)?[^"\\\x00-\x1f]{0,120}$'),
}

KEYS = ("enabled", "ownWorkspace", "steamWorkspace", "monitor", "wineTray", "focusedGameFirst")


def generate(c, lua):
    monitor = c["monitor"][5:] if c["monitor"].startswith("desc:") else c["monitor"]
    values = {**c, "monitor": monitor}
    return {
        "games-settings.lua": "\n".join(["", "return {"] + [f"\t{k} = {lua(values[k])}," for k in KEYS] + ["}", ""]),
        "wine-tray": "# drift-xembedsniproxy.service runs while this file exists.\n" if wine_tray(c) else None,
        "achievements-on": None,
    }


def wine_tray(c):
    return c["enabled"] is True and c["wineTray"] is True


def units(c):
    """The proxy follows the switch at once, not at the next login."""
    return [("start" if wine_tray(c) else "stop", "drift-xembedsniproxy.service")]
