"""drift · Game Streaming for `drift apply` (bin/drift_lib/apply.py), from the driftStreaming settings:

- streaming-on: there while `enabled` is true. drift-streaming.service starts only while it exists
  (ConditionPathExists), so with the switch off nothing of the part runs, at login or later.

The switch on its page runs `drift apply`, which also starts or stops the unit at once (`units`).
Sunshine itself is not started here: the Quick Settings tile does that."""

FILES = ("streaming-on",)
UNIT = "drift-streaming.service"

LIMITS = {}


def generate(c, lua):
    """{file in ~/.config/drift: text, or None to remove it} for the checked values `c`."""
    on = "# drift-streaming.service runs while this file exists.\n"
    return {"streaming-on": on if c["enabled"] else None}


def units(c):
    """On every `drift apply`: the service follows the switch without a new login.
    Switched on, it is enabled too: a unit only started is gone after the next login."""
    return [("enable", UNIT), ("start", UNIT)] if c["enabled"] else [("stop", UNIT)]
