"""A surface is its folder and its part.json: its keys, its other layers, its page's place and
its suites are declared there (`keys`, `layers`, `pageAfter`, `suites`), never registered by hand in
hypr/drift/. `drift lint` fails on:
- a line of hypr/drift/binds.lua or rules.lua that binds for a surface (`drift.on("<qs>")`,
  `drift.installed("<qs>")`) or a layer rule for a namespace other than drift-*, unless it says why
  it can't be part.json's: `registry-exempt: <why>` on the line or in the comment right above it;
- a key with both `shortcut` and `run`, a shortcut the part doesn't list in `shortcuts`, a shortcut
  on a part without a `qs`, the same key declared twice;
- a `pageAfter` that names no page, or one on a part without a page;
- a `machineKeys` name that is no key of the part's defaults.js, `*` beside other names, or
  `machineKeys` on a part without a store;
- a `layers` name of the drift-* kind (the rule for those is there already)."""
import re

from . import common
from .common import exempt_mark, rel, report
from .keys import key_id, parse_spec
from .paths import REPO
from .registry import all_parts, defaults_of, read_defaults

EXEMPT = "registry-exempt:"
GUARD = re.compile(r"drift\.(?:on|installed)\(\s*\"([\w-]+)\"\s*\)")
LAYER_RULE = re.compile(r"layer_rule\(.*namespace\s*=\s*\"([^\"]*)\"\s*[,}]")
DRIFT_LAYERS = "^drift-.*$"


def exempt(raw, i):
    """The line, or the comment line right above it, says `registry-exempt:`."""
    if exempt_mark(raw[i], "registry"):
        return True
    return i > 0 and raw[i - 1].lstrip().startswith("--") and bool(exempt_mark(raw[i - 1], "registry"))


def hand_binds(reg):
    surfaces = {p["qs"] for p in all_parts(reg) if p["kind"] == "surface" and p.get("qs")}
    found = 0
    for f in (REPO / "hypr/drift/binds.lua", REPO / "hypr/drift/rules.lua"):
        raw = f.read_text().splitlines()
        for i, line in enumerate(raw):
            code = line.split("--", 1)[0]
            hit = [n for n in GUARD.findall(code) if n in surfaces]
            rule = [n for n in LAYER_RULE.findall(code) if n != DRIFT_LAYERS]
            if (hit or rule) and not exempt(raw, i):
                found += 1
                what = f"binds for {hit[0]} by hand" if hit else f"has a layer rule for {rule[0]}"
                report("FAIL", f"{rel(f)}:{i + 1}: {what}: declare it in that part's part.json (`keys`, `layers`), "
                               f"or say why it can't be on the line or right above it ({EXEMPT} <why>)")
    return found


def declared(reg):
    stores = {p["store"] for p in all_parts(reg) if p.get("store")}
    seen = {}
    for p in all_parts(reg):
        where = f"parts/{p['id']}/part.json"
        for k in p.get("keys", []):
            if "shortcut" in k and "run" in k:
                report("FAIL", f"{where}: key {k['key']}: `shortcut` or `run`, not both")
            elif "run" not in k:
                name = f"drift{p.get('qs', '')}:{k.get('shortcut', 'toggle')}-"
                if not p.get("qs"):
                    report("FAIL", f"{where}: key {k['key']} fires a shortcut, but the part has no `qs` surface to take it")
                elif name not in p.get("shortcuts", []):
                    report("FAIL", f"{where}: key {k['key']} fires {name}<monitor>, which `shortcuts` doesn't list")
            kid = key_id(*parse_spec(k["key"]))
            if kid in seen:
                report("FAIL", f"{where}: key {k['key']} is declared by {seen[kid]} too")
            seen[kid] = where
        if "pageAfter" in p:
            if not p.get("store"):
                report("FAIL", f"{where}: `pageAfter` on a part without a settings page")
            elif p["pageAfter"] not in stores or p["pageAfter"] == p["store"]:
                report("FAIL", f"{where}: `pageAfter` {p['pageAfter']} is no other page")
        if "machineKeys" in p:
            keys = set(read_defaults(defaults_of(p))[0] or {}) | ({"display"} if p.get("kind") == "widget" else set())
            names = p["machineKeys"]
            if not p.get("store"):
                report("FAIL", f"{where}: `machineKeys` on a part without settings")
            elif "*" in names and len(names) > 1:
                report("FAIL", f"{where}: `machineKeys` \"*\" is every key already; name no others beside it")
            for n in sorted(set(names) - keys - {"*"}):
                report("FAIL", f"{where}: `machineKeys` {n} is no setting of this part's defaults.js")
        if "notificationList" in p and (p.get("kind") != "widget" or p["notificationList"] not in (read_defaults(defaults_of(p))[0] or {})):
            report("FAIL", f"{where}: `notificationList` {p['notificationList']} is no setting of this widget's defaults.js")
        for n in p.get("layers", []):
            if n.startswith("drift-"):
                report("FAIL", f"{where}: layer {n}: every drift-* layer has its rule already; `layers` is for the others")
    return len(seen)


def lint_surfaces(reg):
    before = common.fails
    hand_binds(reg)
    keys = declared(reg)
    if common.fails == before:
        report("ok", f"surfaces: {keys} keys, the layers and the pages' places in part.json, none bound by hand in hypr/drift")
