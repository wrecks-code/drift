"""~/.config/drift/parts.lua: the keys and layers the parts declare in part.json, for
hypr/drift/binds.lua and rules.lua. Written by `drift apply` and `drift install` from every part of
the repo; the Lua side binds a part's keys only while it is installed (and, for a shortcut, on).

A key is {"key", "description", "shortcut" or "run", "section", "locked"}: `shortcut` names the
part's global shortcut fired for the monitor under the pointer (drift<qs>:<shortcut>-<monitor>,
listed in `shortcuts`), `run` a command. `section` is its group on Settings → Keys (Panels when
unset). `layers`: the layer namespaces besides the part's own drift-* one (its "^drift-.*$" rule
covers that) that get no Hyprland layer animation."""
from .luastring import quote
from .paths import DRIFT_CONFIG
from .registry import all_parts, registry

FILE = "parts.lua"
HEADER = "-- Written by `drift apply` from the parts' part.json (keys, layers): edits here are lost.\n"


def entries(reg):
    """([key entries], [layer namespaces]) of every part, in part order."""
    keys, layers = [], []
    for p in all_parts(reg):
        for k in p.get("keys", []):
            e = {"part": p["id"], "qs": p.get("qs") or p["id"], "key": k["key"], "description": k["description"],
                 "section": k.get("section", "Panels")}
            if "run" in k:
                e["run"] = k["run"]
            else:
                e["shortcut"] = k.get("shortcut", "toggle")
            if k.get("locked"):
                e["locked"] = True
            keys.append(e)
        layers += [n for n in p.get("layers", []) if n not in layers]
    return keys, layers


def value(v):
    if v is True:
        return "true"
    return quote(v)


def text(reg=None):
    keys, layers = entries(registry() if reg is None else reg)
    lines = [HEADER + "return {", "\tkeys = {"]
    for k in keys:
        lines.append("\t\t{ " + ", ".join(f"{n} = {value(x)}" for n, x in k.items()) + " },")
    lines += ["\t},", "\tlayers = { " + ", ".join(quote(n) for n in layers) + (" }," if layers else "},"), "}", ""]
    return "\n".join(lines)


def path():
    return DRIFT_CONFIG / FILE
