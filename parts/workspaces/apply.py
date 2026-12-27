"""drift · Workspaces for `drift apply` (bin/drift_lib/apply.py): ~/.config/drift/workspaces-settings.lua,
read by hypr/drift/workspaces.lua.

`monitors` is a list, which `LIMITS` can't check: every entry is checked here, a bad field falls back
to its default and an entry without a usable description is left out (the blocks after it move up)."""
import re
from pathlib import Path

FILE = "workspaces-settings.lua"

# One source, workspaces.js (the page's): a block has BLOCK ids, monitor n's starts at (n - 1) * STRIDE + 1,
# its default workspace is DEFAULT. The generated file carries them to hypr/drift/workspaces.lua.
NUMBERS = {k: int(v) for k, v in re.findall(r"^var (BLOCK|STRIDE|DEFAULT) = (\d+);$",
                                             (Path(__file__).resolve().parent / "workspaces.js").read_text(), re.M)}
BLOCK, STRIDE, DEFAULT = NUMBERS["BLOCK"], NUMBERS["STRIDE"], NUMBERS["DEFAULT"]
MAX_MONITORS = 9

# A monitor description as Hyprland shows it ("Larkin Group Limited L27q-35 EXMPL001"), and
# workspace names: nothing that needs quoting in Lua or breaks a hyprctl selector.
DESC = re.compile(r'^[^"\\\x00-\x1f]{1,120}$')
NAME = re.compile(r"^[\w.+-][\w .+-]{0,31}$")

# Monitor and workspace at login: empty, or a description / a workspace name or id as above.
LIMITS = {
    "startMonitor": re.compile(r'^(desc:)?[^"\\\x00-\x1f]{0,120}$'),
    "startWorkspace": re.compile(r"^([\w.+-][\w .+-]{0,31})?$"),
}


def monitors(raw):
    """The checked list: [{desc, default, names, namesBefore, keep, persistent}]."""
    out, seen = [], set()

    def usable(n):
        # Unique across all monitors: Quickshell matches windows to workspaces by name.
        return isinstance(n, str) and NAME.match(n) and n not in seen

    for m in raw if isinstance(raw, list) else []:
        if not isinstance(m, dict) or len(out) == MAX_MONITORS:
            continue
        desc = m.get("desc")
        desc = desc[5:] if isinstance(desc, str) and desc.startswith("desc:") else desc
        if not (isinstance(desc, str) and DESC.match(desc.strip())):
            continue
        default = m.get("default", DEFAULT)
        if isinstance(default, bool) or not isinstance(default, (int, float)) or not 1 <= default <= BLOCK:
            default = DEFAULT
        names, wanted = [], m.get("names") if isinstance(m.get("names"), list) else []
        for n in wanted:
            if usable(n) and default + len(names) <= BLOCK:
                seen.add(n)
                names.append(n)
        # Before the default, in id order: the last one sits right below it. Taken from the default
        # downward, so what doesn't fit is the start of the list.
        before, wanted = [], m.get("namesBefore") if isinstance(m.get("namesBefore"), list) else []
        for n in reversed(wanted):
            if usable(n) and default - len(before) > 1:
                seen.add(n)
                before.insert(0, n)
        wanted = m.get("keep") if isinstance(m.get("keep"), list) else []
        keep = [n for n in before + names if n in wanted]
        out.append({"desc": desc.strip(), "default": int(default), "names": names, "namesBefore": before, "keep": keep,
                    "persistent": m.get("persistent") is True})
    return out


def generate(c, lua):
    """The file for the checked values `c`; `lua(value)` writes a Lua literal."""
    start = c["startMonitor"].strip()
    start = start[5:] if start.startswith("desc:") else start
    out = ["", "return {", f"\tscroll = {lua(c['scroll'])},", f"\tswapKeys = {lua(c['swapKeys'])},", f"\tkeys = {lua(c['keys'])},",
           f"\ttoWindows = {lua(c['toWindows'])},", f"\tbackToDefault = {lua(c['backToDefault'])},",
           f"\tstartMonitor = {lua(start)},", f"\tstartWorkspace = {lua(c['startWorkspace'].strip())},",
           f"\tblock = {BLOCK},", f"\tstride = {STRIDE},", f"\tdefault = {DEFAULT},", "\tmonitors = {"]
    for m in monitors(c["monitors"]):
        names, before, keep = (", ".join(lua(n) for n in m[k]) for k in ("names", "namesBefore", "keep"))
        out.append(f"\t\t{{ desc = {lua(m['desc'])}, default = {m['default']}, names = {{ {names} }}, namesBefore = {{ {before} }}, "
                   f"keep = {{ {keep} }}, persistent = {lua(m['persistent'])} }},".replace("{  }", "{}"))
    out += ["\t},", "}", ""]
    return "\n".join(out)
