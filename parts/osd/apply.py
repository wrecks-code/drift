"""drift · OSD for `drift apply` (bin/drift_lib/apply.py): ~/.config/drift/osd-settings.lua, read by
hypr/drift/binds.lua. The steps of the volume and brightness keys, so the keys (wpctl, brightnessctl
while the OSD is off) and the OSD (which steps the brightness itself while it runs) use one value."""

FILE = "osd-settings.lua"

# The ranges and choices: part.json `settings`.
LIMITS = {}


def generate(c, lua):
    return "\nreturn " + lua({"volume_step": c["volumeStep"], "brightness_step": c["brightnessStep"]}) + "\n"
