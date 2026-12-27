"""`drift settings set|reset|list|diff|export|import`: settings.json changed the safe way
from a script or a key, the way the settings app does it: under the lock, the file before kept as a
version (`write_settings`), a value typed by its default and checked against the part's LIMITS, then
`drift apply` for what other programs read (the bar's SettingsApply does it too).

Every command takes `--file F` (another settings.json, for tests and scripts): then nothing is
applied and the versions are kept beside that file."""
import json
import sys
from pathlib import Path

from .common import report
from .paths import DRIFT_SETTINGS, KIT, PARTS
from .registry import all_parts, defaults_of, read_defaults, registry
from .settings import SERVICE_DEFAULTS, VERSIONS, drift_lock, is_machine, load_store, lock_of, machine_keys, parse_store, store_text, typed, versions, write_settings

WIDGET_DEFAULTS = KIT / "bar/widget.js"


def all_defaults(reg=None):
    """{store id: {key: default}} for every store of the repo: each part's defaults.js (a bar
    widget's base `display` under it) and driftServices."""
    out = {}
    base = read_defaults(WIDGET_DEFAULTS)[0] or {}
    for p in all_parts(reg or registry()):
        if p.get("store"):
            d = read_defaults(defaults_of(p))[0] or {}
            out[p["store"]] = {**(base if p.get("kind") == "widget" else {}), **d}
    out["driftServices"] = read_defaults(SERVICE_DEFAULTS)[0] or {}
    return out


def limits_of(store, reg=None):
    """What `store`'s keys take: the part's declared ranges and options (part.json `settings`)
    with its apply.py LIMITS over them; {} when it has neither."""
    from .apply import load
    from .declared import limits
    for p in all_parts(reg or registry()):
        f = PARTS / p["id"] / "apply.py"
        if p.get("store") == store:
            return getattr(load(f"drift_apply_{p['id']}", f), "LIMITS", {}) if f.is_file() else limits(p)
    return {}


def kind(default):
    if isinstance(default, bool):
        return "true or false"
    if isinstance(default, (int, float)):
        return "a number"
    if isinstance(default, list):
        return "a list"
    if isinstance(default, dict):
        return "an object"
    return "text"


def checked(store, key, v, defaults):
    """`v` (a JSON value) as it is stored, or raise ValueError why it can't be: its type is its
    default's, and the part's LIMITS take it."""
    d = defaults[key]
    ok = (isinstance(v, bool) if isinstance(d, bool)
          else isinstance(v, (int, float)) and not isinstance(v, bool) if isinstance(d, (int, float))
          else isinstance(v, list) if isinstance(d, list)
          else isinstance(v, dict) if isinstance(d, dict)
          else isinstance(v, str))
    if not ok:
        raise ValueError(f"{store}.{key} takes {kind(d)}, not {json.dumps(v, ensure_ascii=False)}")
    limits = limits_of(store)
    if key in limits:
        from .apply import INVALID, value
        if value(limits, {key: v}, defaults, key) is INVALID:
            from .declared import describe
            why = describe(limits[key]) if hasattr(limits[key], "take") else "is out of its range"
            raise ValueError(f"{store}.{key}: {json.dumps(v, ensure_ascii=False)} {why}")
    if isinstance(v, float) and v.is_integer():
        return int(v)
    return v


def from_text(d, text):
    """A value typed on the command line, read by its default: true/false, a number, a JSON list or
    object, text as is."""
    if isinstance(d, bool):
        if text not in ("true", "false"):
            raise ValueError(f"takes true or false, not {text!r}")
        return text == "true"
    if isinstance(d, (int, float)):
        try:
            n = float(text)
        except ValueError:
            raise ValueError(f"takes a number, not {text!r}") from None
        if n != n:
            raise ValueError(f"takes a number, not {text!r}")
        return int(n) if n.is_integer() else n
    if isinstance(d, (list, dict)):
        try:
            return json.loads(text)
        except ValueError:
            raise ValueError(f"takes {kind(d)} as JSON ({json.dumps(d)}), not {text!r}") from None
    return text


def pop_file(rest):
    """(path, rest without `--file F`)."""
    if "--file" in rest:
        i = rest.index("--file")
        if i + 1 < len(rest):
            return Path(rest[i + 1]), rest[:i] + rest[i + 2:]
    return None, rest


def folder_of(path):
    """Where the versions of `path` are kept: the real ones for settings.json, beside a --file."""
    return VERSIONS if path in (None, DRIFT_SETTINGS) else Path(path).parent / "versions"


def unknown(store, key, defaults):
    if store not in defaults:
        return f"no part keeps its settings under {store!r}"
    if key is not None and key not in defaults[store]:
        return f"{store} has no setting {key!r} (see its defaults.js)"
    return None


def change(path, edit):
    """Read settings.json under the lock, let `edit(store)` change it, write it if it did. The
    exit code; nothing is written when the file can't be read."""
    target = path or DRIFT_SETTINGS
    with drift_lock(lock_of(target)):
        store, problem = load_store(target)
        if store is None:
            report("FAIL", f"settings.json {problem}: nothing written (`drift settings restore good`)")
            return 1
        code = edit(store)
        if code:
            return code
        wrote = write_settings(store, target, folder_of(path))
    if wrote and path is None:
        from .apply import apply
        apply(reload=True, if_changed=True)
    return 0


def cmd_set(rest):
    path, rest = pop_file(rest)
    if len(rest) != 3:
        report("FAIL", "drift settings set <store> <key> <value>")
        return 2
    store, key, text = rest
    defaults = all_defaults()
    why = unknown(store, key, defaults)
    if why:
        report("FAIL", why + ": nothing written")
        return 2
    try:
        v = checked(store, key, from_text(defaults[store][key], text), defaults[store])
    except ValueError as e:
        report("FAIL", f"{store}.{key} {e}: nothing written" if str(e).startswith("takes") else f"{e}: nothing written")
        return 2

    def edit(s):
        group = s.get(store) if isinstance(s.get(store), dict) else {}
        s[store] = {**group, key: v}

    code = change(path, edit)
    if code == 0:
        report("ok", f"{store}.{key} = {json.dumps(v, ensure_ascii=False)}")
    return code


def cmd_reset(rest):
    path, rest = pop_file(rest)
    if len(rest) not in (1, 2):
        report("FAIL", "drift settings reset <store> [key]")
        return 2
    store, key = rest[0], rest[1] if len(rest) > 1 else None
    defaults = all_defaults()
    why = unknown(store, key, defaults)
    if why:
        report("FAIL", why + ": nothing written")
        return 2

    def edit(s):
        group = s.get(store) if isinstance(s.get(store), dict) else {}
        if key is None:
            s.pop(store, None)
            return
        group = {k: v for k, v in group.items() if k != key}
        if group:
            s[store] = group
        else:
            s.pop(store, None)

    code = change(path, edit)
    if code == 0:
        report("ok", f"{store}.{key} is its default again" if key else f"every setting of {store} is its default again")
    return code


def current(store, defaults):
    """{store: {key: (value as read, default, set)}}; `set` is a stored value that differs from the default."""
    out = {}
    for sid, d in sorted(defaults.items()):
        group = store.get(sid) if isinstance(store.get(sid), dict) else {}
        out[sid] = {k: (typed(dk, group.get(k)), dk, typed(dk, group.get(k)) != dk) for k, dk in d.items()}
    return out


def cmd_list(rest):
    path, rest = pop_file(rest)
    changed, as_json = "--changed" in rest, "--json" in rest
    # Only the keys `drift settings sync` shares, or only this machine's (part.json `machineKeys`).
    side = "shared" if "--shared" in rest else "machine" if "--machine" in rest else ""
    if "--shared" in rest and "--machine" in rest:
        report("FAIL", "--shared or --machine, not both")
        return 2
    store, problem = load_store(path)
    if store is None:
        report("FAIL", f"settings.json {problem}")
        return 1
    rows = current(store, all_defaults())
    if side:
        machine = machine_keys()
        rows = {sid: {k: r for k, r in keys.items() if is_machine(sid, k, machine) == (side == "machine")} for sid, keys in rows.items()}
        rows = {sid: keys for sid, keys in rows.items() if keys}
    if as_json:
        print(json.dumps({sid: {k: v for k, (v, _, c) in keys.items() if c or not changed} for sid, keys in rows.items()
                          if any(c or not changed for _, _, c in keys.values())}, indent=2, ensure_ascii=False))
        return 0
    for sid, keys in rows.items():
        for k, (v, d, c) in keys.items():
            if c or not changed:
                print(f"{sid}.{k} = {json.dumps(v, ensure_ascii=False)}" + (f"  (default {json.dumps(d, ensure_ascii=False)})" if c else ""))
    return 0


def flat(store):
    """{"store.key": stored value} of a settings object ($version aside)."""
    out = {}
    for sid, group in (store or {}).items():
        if sid.startswith("$"):
            continue
        if isinstance(group, dict):
            out.update({f"{sid}.{k}": v for k, v in group.items()})
        else:
            out[sid] = group
    return out


def cmd_diff(rest):
    path, rest = pop_file(rest)
    have = versions(folder_of(path))
    try:
        n = int(rest[0]) if rest else 1
        f = have[n - 1] if n >= 1 else None
    except (ValueError, IndexError):
        f = None
    if not f:
        report("FAIL", f"no version {rest[0] if rest else 1!r}: pick 1 to {len(have)}" if have else "no older versions kept yet")
        return 2
    old = parse_store(f[0].read_text())
    now, problem = load_store(path)
    if old is None or now is None:
        report("FAIL", "that version or settings.json does not parse")
        return 1
    a, b = flat(old), flat(now)
    lines = []
    for k in sorted(set(a) | set(b)):
        if a.get(k, None) != b.get(k, None) or (k in a) != (k in b):
            was = json.dumps(a[k], ensure_ascii=False) if k in a else "(unset)"
            is_ = json.dumps(b[k], ensure_ascii=False) if k in b else "(unset)"
            lines.append(f"{k}: {was} -> {is_}")
    print("\n".join(lines) if lines else f"settings.json is the same as version {rest[0] if rest else 1}")
    return 0


def cmd_export(rest):
    path, rest = pop_file(rest)
    store, problem = load_store(path)
    if store is None:
        report("FAIL", f"settings.json {problem}")
        return 1
    text = store_text(store)
    if rest and rest[0] != "-":
        Path(rest[0]).write_text(text, encoding="utf-8")
        report("ok", f"wrote {rest[0]}")
    else:
        sys.stdout.write(text)
    return 0


def cmd_import(rest):
    """A whole or partial settings object merged in: unknown stores and keys and values of the wrong
    type are named and left out, the rest is written in one go, the file before kept."""
    path, rest = pop_file(rest)
    if len(rest) != 1:
        report("FAIL", "drift settings import <file> (- for stdin)")
        return 2
    try:
        text = sys.stdin.read() if rest[0] == "-" else Path(rest[0]).read_text(encoding="utf-8")
    except OSError as e:
        report("FAIL", f"{rest[0]}: {e.strerror or e}")
        return 2
    given = parse_store(text)
    if given is None:
        report("FAIL", f"{rest[0]} is not a JSON object of settings: nothing written")
        return 2
    defaults = all_defaults()
    take = {}
    for sid, group in given.items():
        if sid.startswith("$"):
            continue
        if not isinstance(group, dict):
            report("WARN", f"{sid} is not an object: left out")
            continue
        for k, v in group.items():
            why = unknown(sid, k, defaults)
            if why:
                report("WARN", why + ": left out")
                continue
            try:
                take.setdefault(sid, {})[k] = checked(sid, k, v, defaults[sid])
            except ValueError as e:
                report("WARN", f"{e}: left out")

    def edit(s):
        for sid, group in take.items():
            s[sid] = {**(s.get(sid) if isinstance(s.get(sid), dict) else {}), **group}

    code = change(path, edit)
    if code == 0:
        report("ok", f"{sum(len(g) for g in take.values())} settings taken from {rest[0]}")
    return code


COMMANDS = {"set": cmd_set, "reset": cmd_reset, "list": cmd_list, "diff": cmd_diff, "export": cmd_export, "import": cmd_import}
