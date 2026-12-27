"""The window rules in the user's own Lua, for the Window Rules page to list read-only (as Settings → Keys
lists the keys bound there): every line with `hl.window_rule(` in hyprland.lua and the files it requires
(bin/drift_lib/hypr.py `required`), Drift's own files left out. `yours.py [hypr folder]` prints
[{"file": "~/.config/hypr/<file>", "line": n, "text": "<the line>", "app": "<class match or "">"}]."""
import json
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "bin"))

RULE = re.compile(r"\bhl\.window_rule\s*\(")
# The class it matches, as written: class = "…", '…' or [[…]].
CLASS = re.compile(r"""\bclass\s*=\s*(?:"([^"]*)"|'([^']*)'|\[\[(.*?)\]\])""")
LONGEST = 160


def readable(pattern):
    """"^(org\\.gnome\\.Calculator)$" -> "org.gnome.Calculator": the class as a person reads it."""
    p = re.sub(r"^\^\(?|\)?\$$", "", pattern)
    return re.sub(r"\\+(.)", r"\1", p)


def rules(hypr):
    """[{file, line, text, app}] of the hl.window_rule lines in the user's own Lua under `hypr`."""
    from drift_lib.helpers import required
    hypr = Path(hypr)
    files = [hypr / "hyprland.lua"] + [hypr / (n.replace(".", "/") + ".lua") for n in sorted(required(hypr)) if n.split(".")[0] != "drift"]
    out = []
    for f in files:
        try:
            lines = f.read_text(errors="replace").splitlines() if f.is_file() else []
        except OSError:
            continue
        for n, line in enumerate(lines, 1):
            code = line.strip()
            if code.startswith("--") or not RULE.search(code):
                continue
            m = CLASS.search(code)
            out.append({"file": "~/.config/hypr/" + str(f.relative_to(hypr)), "line": n,
                        "text": code if len(code) <= LONGEST else code[:LONGEST - 1] + "…",
                        "app": readable(next(g for g in m.groups() if g is not None)) if m else ""})
    return out


if __name__ == "__main__":
    from drift_lib.paths import HYPR
    print(json.dumps(rules(sys.argv[1] if len(sys.argv) > 1 else HYPR)))
