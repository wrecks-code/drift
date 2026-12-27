"""drift · Autostart for `drift apply` (bin/drift_lib/apply.py): ~/.config/drift/autostart-settings.lua,
read by hypr/drift/pickup.lua. Switched off, the list of open apps goes too."""
from drift_lib.paths import DRIFT_STATE

FILE = "autostart-settings.lua"
LIMITS = {}


def generate(c, lua):
    return f"\nreturn {{ pickUp = {lua(c['pickUp'])} }}\n"


def live(c, changed, run):
    if c["pickUp"] == "off":
        (DRIFT_STATE / "autostart/open-apps.json").unlink(missing_ok=True)
    return []
