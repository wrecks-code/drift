"""The keys a part declares: part.json's `settings` block, one entry per key of its store, the
one place that names a key's label, range, unit, options or pattern. Defaults stay in defaults.js.

    "settings": {
      "gapsIn": {"label": "Gaps between windows", "min": 0, "max": 40, "unit": "px", "limit": [0, 100]},
      "blur": {"label": "Blur behind see-through windows", "options": [{"value": 0, "label": "Off"}, …]},
      "cursorTheme": {"label": "Cursor", "options": "computed"},
      "prefix": {"label": "Prefix", "pattern": "^[a-z]*$"}
    }

- A number: `min`, `max` (both), optional `step` and `unit`. `limit` [low, high], around the range, for
  the few keys where `drift apply` takes more than the slider offers (a hand-set gap of 60); without
  it the range is the limit.
- A choice: `options`, a list of {value, label}; "computed" for a list only known at run time
  (monitors, apps, fonts, themes): it stays in QML, only its type is checked.
- Text: `pattern`, a regular expression the whole value must match.
- For the Changed page (surfaces/settings/changed.js): `count`, what one entry of a list is
  ("widget": "3 widgets"); `words`, what a stored value is called ({"": "All drives"}, "" also the
  empty list).

Read by `drift apply` (`limits`, merged under a part's own apply.py LIMITS, which only keep what a
declaration can't say: lint fails a second range), `drift settings set`, `drift doctor`
(`stored_problems`: every stored value outside its declaration, a WARN; the file is never rewritten)
and `drift lint` (`declaration_problems`; `page_repeats`: a page writing a declared label, range or
option list again; `consumer_repeats`: a surface clamping a declared key with its own numbers or
list); in QML by `Parts.declared(store, key)`, `Parts.clamp`, `Parts.option` (kit/qs/Parts.qml) and
the kit rows."""
import json
import re

from .registry import all_parts, defaults_of, read_defaults

FIELDS = {"label", "min", "max", "step", "unit", "limit", "options", "pattern", "count", "words"}


class Range:
    """A number from `low` to `high`; a whole number unless `whole` is False (a fractional step)."""

    def __init__(self, low, high, whole=True):
        self.low, self.high, self.whole = low, high, whole

    def take(self, v):
        if not self.low <= v <= self.high:
            return None
        return int(v) if self.whole and float(v).is_integer() else v

    def __repr__(self):
        return f"{self.low}..{self.high}"


class Options:
    """One of `values`; the declared value comes back (2.0 stored is the option 2)."""

    def __init__(self, values):
        self.values = list(values)

    def take(self, v):
        for o in self.values:
            if o == v and isinstance(o, bool) == isinstance(v, bool):
                return o
        return None

    def __repr__(self):
        return ", ".join(json.dumps(v, ensure_ascii=False) for v in self.values)


def number(v):
    return isinstance(v, (int, float)) and not isinstance(v, bool)


def limit_of(entry):
    """What `drift apply` takes for one declared key: a Range, Options, a compiled pattern, or None."""
    if not isinstance(entry, dict):
        return None
    if isinstance(entry.get("options"), list):
        return Options(o.get("value") for o in entry["options"] if isinstance(o, dict))
    if number(entry.get("min")) and number(entry.get("max")):
        low, high = entry["limit"] if isinstance(entry.get("limit"), list) and len(entry["limit"]) == 2 else (entry["min"], entry["max"])
        whole = all(float(n).is_integer() for n in (low, high, entry.get("step", 1)) if number(n))
        return Range(low, high, whole)
    if isinstance(entry.get("pattern"), str):
        try:
            return re.compile(f"(?:{entry['pattern']})\\Z")
        except re.error:
            return None
    return None


def declared(p):
    """The part's `settings` block, {} when it has none."""
    s = p.get("settings")
    return s if isinstance(s, dict) else {}


def limits(p):
    """{key: limit} for every declared key that has one (limit_of)."""
    out = {}
    for key, entry in declared(p).items():
        lim = limit_of(entry)
        if lim is not None:
            out[key] = lim
    return out


def part_of_store(store, reg):
    for p in all_parts(reg):
        if p.get("store") == store:
            return p
    return None


def describe(lim):
    if isinstance(lim, Range):
        return f"outside {lim!r}"
    if isinstance(lim, Options):
        return f"not one of {lim!r}"
    return f"does not match {lim.pattern[3:-3]!r}"


def declaration_problems(p, defaults):
    """What `drift lint` fails on in one part's `settings` block: the shape, a key its defaults.js
    lacks, a default outside its own range, options or pattern."""
    out = []
    where = f"parts/{p['id']}/part.json settings"
    block = p.get("settings")
    if block is None:
        return out
    if not isinstance(block, dict):
        return [f"{where}: an object {{key: description}}"]
    if not p.get("store"):
        out.append(f"{where}: the part has no store")
    for key, e in block.items():
        here = f"{where}.{key}"
        if not isinstance(e, dict):
            out.append(f"{here}: an object")
            continue
        extra = sorted(set(e) - FIELDS)
        if extra:
            out.append(f"{here}: unknown fields {', '.join(extra)}")
        if key not in (defaults or {}):
            out.append(f"{here}: not a key of its defaults.js")
            continue
        d = defaults[key]
        kinds = [k for k in ("options", "min", "pattern") if k in e]
        if len(kinds) > 1 or ("max" in e) != ("min" in e):
            out.append(f"{here}: one of `options`, `min` with `max`, or `pattern`")
            continue
        if "options" in e:
            opts = e["options"]
            if opts == "computed":
                continue
            if not isinstance(opts, list) or not opts or not all(isinstance(o, dict) and "value" in o and set(o) <= {"value", "label"} for o in opts):
                out.append(f"{here}: `options` is a list of {{value, label}} or \"computed\"")
                continue
            vals = [o["value"] for o in opts]
            if len({json.dumps(v) for v in vals}) != len(vals):
                out.append(f"{here}: an option value twice")
            if any(type(v) is not type(d) and not (number(v) and number(d)) for v in vals):
                out.append(f"{here}: an option of another type than the default {json.dumps(d)}")
            elif Options(vals).take(d) is None:
                out.append(f"{here}: the default {json.dumps(d)} is not one of the options")
        elif "min" in e:
            if not number(d):
                out.append(f"{here}: a range on a key whose default is not a number")
                continue
            if not (number(e["min"]) and number(e["max"]) and e["min"] < e["max"]):
                out.append(f"{here}: `min` below `max`, both numbers")
                continue
            if "step" in e and not (number(e["step"]) and e["step"] > 0):
                out.append(f"{here}: `step` is a number above 0")
            if "limit" in e:
                lim = e["limit"]
                if not (isinstance(lim, list) and len(lim) == 2 and all(number(n) for n in lim) and lim[0] <= e["min"] and lim[1] >= e["max"]):
                    out.append(f"{here}: `limit` is [low, high] around min..max")
            if not e["min"] <= d <= e["max"]:
                out.append(f"{here}: the default {d} is outside {e['min']}..{e['max']}")
        elif "pattern" in e:
            lim = limit_of(e)
            if lim is None:
                out.append(f"{here}: `pattern` is not a regular expression")
            elif not isinstance(d, str) or not lim.match(d):
                out.append(f"{here}: the default {json.dumps(d)} does not match its pattern")
        if "count" in e and not isinstance(d, list):
            out.append(f"{here}: `count` names the entries of a list")
        words = e.get("words", {})
        if not isinstance(words, dict) or not all(isinstance(w, str) and w.strip() for w in words.values()):
            out.append(f"{here}: `words` is {{stored value: text}}")
        for k in ("label", "unit", "count"):
            if k in e and not (isinstance(e[k], str) and e[k].strip()):
                out.append(f"{here}: `{k}` is text")
        if ("limit" in e or "step" in e) and "min" not in e:
            out.append(f"{here}: `limit` and `step` go with `min` and `max`")
        if "unit" in e and not number(d):
            out.append(f"{here}: `unit` on a key whose default is not a number")
    return out


def stored_problems(store, reg):
    """Every stored value of a declared key that its declaration does not take: ["<store>.<key>: 60
    is outside 0..40", …]. What apply and the surfaces do with it (keep the last value, use the
    default) is theirs; the file is not rewritten. A value of the wrong type is also named."""
    from .apply import INVALID, value
    out = []
    for p in all_parts(reg):
        lims = limits(p)
        group = store.get(p.get("store")) if p.get("store") else None
        if not lims or not isinstance(group, dict):
            continue
        defaults = read_defaults(defaults_of(p))[0] or {}
        for key, lim in lims.items():
            if key not in group or key not in defaults:
                continue
            if value(lims, group, defaults, key) is INVALID:
                out.append(f"{p['store']}.{key}: {json.dumps(group[key], ensure_ascii=False)} {describe(lim)}")
    return out


# ---- What a page or a surface may no longer write itself (lint) ----

# The kit's rows bound to a page key that read their declaration (kit/qs/declared.js).
DECLARED_ROWS = {"DriftSlider", "DriftSegments", "DriftSelect", "DriftTiles", "DriftToggle", "DriftText",
                 "DriftNumberRow"}
# A row's property and the declaration field it repeats.
REPEATS = {"text": "label", "minimum": "min", "maximum": "max", "step": "step", "unit": "unit", "options": "options"}


def _skip_string(src, i):
    i += 1
    while src[i] != '"':
        i += 2 if src[i] == "\\" else 1
    return i


def _object_end(src, open_at):
    """The index after the `}` that closes the `{` at open_at (strings and // comments skipped)."""
    depth, i = 0, open_at
    while i < len(src):
        c = src[i]
        if c == '"':
            i = _skip_string(src, i)
        elif src.startswith("//", i):
            i = src.find("\n", i)
            if i < 0:
                break
            continue
        elif c in "{[(":
            depth += 1
        elif c in "}])":
            depth -= 1
            if depth == 0:
                return i + 1
        i += 1
    return len(src)


def _properties(src, start, end):
    """{name: (offset, value text)} of an object's own statements (`name: value`, split at ; or a
    line end at depth 0); nested objects are values, not statements."""
    out, depth, i, s = {}, 0, start, start

    def take(a, b):
        m = re.match(r"\s*([\w.]+)\s*:\s*(.*?)\s*$", src[a:b], re.S)
        if m and m.group(1) not in out:
            out[m.group(1)] = (a, m.group(2))
    while i < end:
        c = src[i]
        if c == '"':
            i = _skip_string(src, i)
        elif src.startswith("//", i):
            i = src.find("\n", i)
            continue
        elif c in "{[(":
            depth += 1
        elif c in "}])":
            depth -= 1
        elif depth == 0 and c in ";\n":
            take(s, i)
            s = i + 1
        i += 1
    take(s, end)
    return out


def page_repeats(src, settings):
    """[(line, message)]: a kit row bound to a declared key that writes its declared label, range,
    unit or option list again as a literal (an empty text, `text: ""`, is a row without one)."""
    out = []
    for m in re.finditer(r"\b(Drift\w+)\s*\{", src):
        if m.group(1) not in DECLARED_ROWS:
            continue
        open_at = m.end() - 1
        props = _properties(src, open_at + 1, _object_end(src, open_at) - 1)
        if "page" not in props or "key" not in props:
            continue
        key = props["key"][1].strip('"')
        entry = settings.get(key)
        if not isinstance(entry, dict):
            continue
        for prop, field in REPEATS.items():
            if prop not in props or field not in entry:
                continue
            at, val = props[prop]
            literal = re.fullmatch(r'"(?:[^"\\]|\\.)*"|-?\d+(?:\.\d+)?', val) or (prop == "options" and val.startswith("["))
            if not literal or val == '""':
                continue
            out.append((src.count("\n", 0, at) + 1, f'{key}: `{prop}` again; part.json `settings` has it ({field})'))
    return out


# A surface's own clamp or list for a key: `Math.max(10, conf.dim)`, `["a", "b"].includes(conf.mode)`.
CONF_STORE = re.compile(r'\bconf\s*:\s*DS\.read\(DriftSettings\.store\("(\w+)"\)')
OWN_CLAMP = re.compile(r"Math\.(?:max|min)\([^;\n]*?\bconf\??\.(\w+)\b")
OWN_LIST = re.compile(r"\[[^\]\n]*\]\.includes\(\s*conf\??\.(\w+)\s*\)")


def consumer_repeats(src, settings_of_store):
    """[(line, message)]: in a file that reads one store as `conf` (DS.read), a clamp with numbers of
    its own or a list of its own for a key whose range or options are declared: use Parts.clamp /
    Parts.option, so the surface takes what the page offers."""
    m = CONF_STORE.search(src)
    settings = settings_of_store.get(m.group(1), {}) if m else {}
    out = []
    for n, line in enumerate(src.splitlines(), 1):
        for rx, kind, field in ((OWN_CLAMP, "a clamp of its own", "min"), (OWN_LIST, "a list of its own", "options")):
            for hit in rx.finditer(line):
                entry = settings.get(hit.group(1))
                if not isinstance(entry, dict) or field not in entry or entry.get("options") == "computed":
                    continue
                if kind == "a clamp of its own" and not re.search(r"\(\s*-?\d|,\s*-?\d", hit.group(0) + line[hit.end():]):
                    continue
                use = "Parts.clamp" if field == "min" else "Parts.option"
                out.append((n, f"{hit.group(1)}: {kind}; part.json `settings` declares it, read it with {use}"))
    return out
