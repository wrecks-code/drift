"""drift · Clipboard for `drift apply` (bin/drift_lib/apply.py): clipboard-store.conf, with how many
entries the history keeps and whether a password manager's copy is left out. cliphist.service runs
`drift-clip-store` once per copy, which reads it and hands cliphist the number as `-max-items`, so
nothing has to be restarted. The oldest entries go with the next copy. cliphist's own config file
(~/.config/cliphist/config) is the user's and stays untouched. And clip-share-on, there while "Share
with another machine" is on: drift-clip-share.service starts only while it exists and a machine is
paired (ConditionPathExists)."""
from drift_lib.registry import off_ids

FILES = ["clipboard-store.conf", "clip-share-on"]
UNIT = "drift-clip-share.service"

# The choices: part.json `settings`.
LIMITS = {}


def generate(c, lua):
    return {
        "clipboard-store.conf": f"max-items {c['maxItems']}\nleave-out-passwords {'true' if c['leaveOutPasswords'] else 'false'}\n",
        "clip-share-on": "# drift-clip-share.service runs while this file exists.\n" if c["sharing"] else None,
    }


def units(c):
    """Sharing follows its switch at once, and ends with the part."""
    return [("enable", UNIT), ("start", UNIT)] if c["sharing"] and "clipboard" not in off_ids() else [("stop", UNIT)]
