"""`drift settings [page]`: open the settings app (drift-settings.service) on a page.
`drift settings restore [<n>]`: the kept versions of settings.json, and one of them put back.
`drift settings restore --json`: the same list for the settings app (System → Updates →
Advanced): number, time, settings groups, and which groups the next write changed.
`drift settings restore good [<text>]`: back to the last settings.json that works (the app's
"Changes are not saved" row): `<text>` when it parses (the values the app read last), else the
newest kept version.

Older versions: before a write that changes ~/.config/drift/settings.json, every writer (the
settings app through `DriftSettings.set`, which runs `drift settings keep`, and the Python side
through `write_settings`) keeps the file as it was in VERSIONS: the last KEEP good ones, at most one
per GAP seconds, so a slider drag keeps the state before it and not every step. A text that does
not parse is kept beside them as broken-<date>-<time>.txt (a hand edit is never lost).

One write rule: every writer replaces the file atomically, a new file renamed over it
(`write_atomic`). Every watcher survives that: the QML FileViews re-add the path on change
(tests/qml/settings.qml), drift-wallpaper and drift-night-light watch the folder (close_write,
moved_to). One lock: `drift_lock` around every read-modify-write of settings.json and
session.json (an flock on ~/.config/drift/.lock, with the holder's pid in it for the QML side,
kit/qs/store.js, which cannot flock and waits while that process lives)."""
import copy
import fcntl
import json
import os
import re
import time
from contextlib import contextmanager
from datetime import datetime
from pathlib import Path

from .common import rel, report, run
from .helpers import as_list, write_atomic
from .paths import runtime_dir, DRIFT_CONFIG, DRIFT_SETTINGS, DRIFT_STATE, KIT, LIVE, USER_WIDGETS
from .registry import all_parts, defaults_of, read_defaults

UNIT = "drift-settings"
VERSIONS = DRIFT_STATE / "settings"
KEEP = 20
GAP = 60
STAMP = "%Y%m%d-%H%M%S"
LOCK = DRIFT_CONFIG / ".lock"
# After taking the lock: a QML read-modify-write that began just before the pid was in the file
# (a few milliseconds, kit/qs/store.js) is done by then.
GRACE = 0.1
_held = {}


@contextmanager
def drift_lock(lock=None):
    """Hold the lock on settings.json and session.json (an flock on `lock`, default
    ~/.config/drift/.lock) for one read-modify-write. Holding it again in the same process is a no-op."""
    lock = Path(lock or LOCK)
    key = str(lock.resolve()) if lock.parent.exists() else str(lock)
    if _held.get(key):
        _held[key] += 1
        try:
            yield
        finally:
            _held[key] -= 1
        return
    lock.parent.mkdir(parents=True, exist_ok=True)
    with open(lock, "a+") as fh:
        fcntl.flock(fh, fcntl.LOCK_EX)
        _held[key] = 1
        try:
            fh.truncate(0)
            fh.write(f"{os.getpid()}\n")
            fh.flush()
            if GRACE:
                time.sleep(GRACE)
            yield
        finally:
            _held.pop(key, None)
            fh.truncate(0)
            fh.flush()
            fcntl.flock(fh, fcntl.LOCK_UN)


def parse_store(text):
    """settings.json's text -> its object, or None when it is not a JSON object."""
    try:
        j = json.loads(text)
    except ValueError:
        return None
    return j if isinstance(j, dict) else None


def typed(default, x):
    """A stored value read by its default, the rule of kit/qs/settings.js `value()`: unset, null or
    "" -> the default; a boolean default -> true or "true" are true, anything else false; a number
    default -> the number, the default when it is none; a list default -> as_list; else as is."""
    if x is None or x == "":
        return default
    if isinstance(default, bool):
        return x is True or x == "true"
    if isinstance(default, (int, float)):
        try:
            n = float(x) if not isinstance(x, bool) else None
        except (TypeError, ValueError):
            n = None
        if n is None or n != n:
            return default
        return int(n) if n.is_integer() else n
    if isinstance(default, list):
        return as_list(x) if isinstance(x, (list, str)) else default
    return x


def defaults_for(store_id, reg=None):
    """The defaults.js of the part whose settings live under `store_id` (driftScreenshots), or None."""
    from .registry import registry
    if store_id == "driftServices":
        return read_defaults(SERVICE_DEFAULTS)[0]
    part = next((p for p in all_parts(reg or registry()) if p.get("store") == store_id), None)
    return read_defaults(defaults_of(part))[0] if part else None


def conf(store_id, path=None, reg=None):
    """One part's settings, the one way helpers read them: every key of its defaults.js,
    the stored value typed by the default. The defaults alone when settings.json is missing or
    broken; None when no part has that store."""
    defaults = defaults_for(store_id, reg)
    if defaults is None:
        return None
    store, _ = load_store(path)
    group = (store or {}).get(store_id)
    group = group if isinstance(group, dict) else {}
    return {k: typed(d, group.get(k)) for k, d in defaults.items()}


def as_text(v):
    """A value for a shell: true/false, a number without a needless .0, text as is, lists and
    objects as JSON."""
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, str):
        return v
    if isinstance(v, float) and v.is_integer():
        return str(int(v))
    return json.dumps(v)


def get(rest):
    """drift settings get [--file F] <store> [key]: one key as text, or the whole group as JSON."""
    path = None
    if rest[:1] == ["--file"] and len(rest) > 1:
        path, rest = Path(rest[1]), rest[2:]
    if not rest:
        report("FAIL", "drift settings get [--file F] <store> [key]: which store (driftScreenshots)")
        return 2
    c = conf(rest[0], path)
    if c is None:
        report("FAIL", f"no part keeps its settings under {rest[0]!r}")
        return 2
    if len(rest) < 2:
        print(json.dumps(c, indent=2))
        return 0
    if rest[1] not in c:
        report("FAIL", f"{rest[0]} has no setting {rest[1]!r} (see its defaults.js)")
        return 2
    print(as_text(c[rest[1]]))
    return 0


def store_problem(store):
    """Why a parsed settings.json can't be the store, or None: it is an object, and so is each of its
    groups (`$version` and the other `$` keys aside)."""
    if not isinstance(store, dict):
        return "is not a JSON object"
    kinds = {str: "a string", list: "a list", bool: "true or false", int: "a number", float: "a number", type(None): "null"}
    bad = [f"{k} is {kinds.get(type(v), type(v).__name__)}" for k, v in sorted(store.items()) if not k.startswith("$") and not isinstance(v, dict)]
    return f"is not a JSON object of objects ({', '.join(bad)})" if bad else None


def load_store(path=None):
    """(store, problem) for settings.json: the store ({} when there is no file), or None and why it
    can't be used (unreadable, no JSON, not an object of objects)."""
    path = path or DRIFT_SETTINGS
    try:
        text = path.read_text()
    except FileNotFoundError:
        return {}, None
    except (OSError, UnicodeDecodeError) as e:
        return None, f"unreadable ({getattr(e, 'strerror', None) or e})"
    try:
        store = json.loads(text)
    except ValueError as e:
        return None, f"unreadable ({e})"
    problem = store_problem(store)
    return (None, problem) if problem else (store, None)


def versions(folder=None):
    """The kept versions, newest first: (path, when as epoch seconds). Within one second by the
    counter keep_version adds (<stamp>, <stamp>-1, <stamp>-2 …), not by name: "." sorts after
    "-", so by name the first of a second was listed as the newest."""
    out = []
    for f in (folder or VERSIONS).glob("*.json"):
        try:
            when = datetime.strptime(f.stem[:15], STAMP).timestamp()
            count = int(f.stem[16:]) if len(f.stem) > 15 else 0
        except ValueError:
            continue
        out.append((f, when, count))
    return [(f, when) for f, when, _ in sorted(out, key=lambda v: (v[1], v[2]), reverse=True)]


def keep_version(text, now=None, folder=None, limit=KEEP, gap=GAP):
    """Keep `text` (settings.json as it is before a write) as a version. Not kept: a text that is
    not a JSON object, one equal to the newest version, or one within `gap` seconds of it (unless
    gap is 0). The oldest beyond `limit` go. Returns the new file or None."""
    folder = folder or VERSIONS
    now = time.time() if now is None else now
    if parse_store(text) is None:
        return None
    have = versions(folder)
    if have:
        newest, when = have[0]
        if newest.read_text() == text or (gap and now - when < gap):
            return None
    folder.mkdir(parents=True, exist_ok=True)
    stamp = time.strftime(STAMP, time.localtime(now))
    f, i = folder / f"{stamp}.json", 1
    while f.exists():
        f, i = folder / f"{stamp}-{i}.json", i + 1
    f.write_text(text, encoding="utf-8")
    for old, _ in versions(folder)[limit:]:
        old.unlink()
    return f


def keep_broken(text, folder=None):
    """Keep `text` that does not parse beside the versions as broken-<date>-<time>.txt (not
    listed by `restore`), unless the newest one holds the same text. Returns the file or None."""
    folder = folder or VERSIONS
    if not text.strip() or parse_store(text) is not None:
        return None
    have = sorted(folder.glob("broken-*.txt")) if folder.is_dir() else []
    if have and have[-1].read_text() == text:
        return None
    folder.mkdir(parents=True, exist_ok=True)
    f, i = folder / f"broken-{time.strftime(STAMP)}.txt", 1
    while f.exists():
        f, i = folder / f"broken-{time.strftime(STAMP)}-{i}.txt", i + 1
    f.write_text(text, encoding="utf-8")
    return f


def store_text(store, stamp=None):
    """settings.json's text for `store`: "$version" first, the store's own stamp kept (`stamp`
    instead when given). Only `drift migrate` raises it."""
    return json.dumps({"$version": stamp_of(store) if stamp is None else stamp,
                       **{k: v for k, v in store.items() if k != "$version"}}, indent=2, ensure_ascii=False) + "\n"


def write_settings(store, path=None, folder=None):
    """The one way Python writes settings.json: keep the version before it, then replace it
    atomically. `store` is the whole object; "$version" comes first and stays the store's own. A store equal to the file
    writes nothing. The caller holds `drift_lock` from its read on (taken here too, for a lone write)."""
    path = path or DRIFT_SETTINGS
    text = store_text(store)
    with drift_lock(lock_of(path)):
        old = path.read_text() if path.exists() else ""
        if old == text:
            return False
        if old:
            keep_version(old, folder=folder) or keep_broken(old, folder=folder)
        write_atomic(path, text)
        date_changes(path, folder)
    return True


# When each key last changed (read by `drift settings sync`): changed.json beside the kept
# versions, {"seen": {"store.key": value}, "at": {"store.key": epoch seconds}}. date_changes() compares
# settings.json with what it saw last and dates every key that differs (set, changed or removed) to
# the file's modification time, so every writer counts: Python (write_settings), the settings app
# (`drift settings stamp` after its write), a hand edit (at the next stamp; the sync stamps first).
# On a machine's first stamp every key gets 0: older than any change made after it.
CHANGED = "changed.json"


def changed_file(path=None, folder=None):
    """changed.json of `path`: with the real versions for settings.json, beside a --file's."""
    if folder is None:
        folder = VERSIONS if path in (None, DRIFT_SETTINGS) else Path(path).parent / "versions"
    return Path(folder) / CHANGED


def read_changed(path=None, folder=None):
    """changed.json's {"seen", "at"}, or None when there is none yet (or it does not parse)."""
    try:
        d = json.loads(changed_file(path, folder).read_text())
    except (OSError, ValueError):
        return None
    return d if isinstance(d, dict) and isinstance(d.get("seen"), dict) and isinstance(d.get("at"), dict) else None


def flat_store(store):
    """{"store.key": value} of a settings object, "$version" aside; a group that is no object is one entry."""
    out = {}
    for sid, group in (store or {}).items():
        if sid.startswith("$"):
            continue
        if isinstance(group, dict):
            out.update({f"{sid}.{k}": v for k, v in group.items()})
        else:
            out[sid] = group
    return out


def same(a, b):
    """Equal as JSON: true is not 1, 1 is 1.0."""
    return json.dumps(a, sort_keys=True) == json.dumps(b, sort_keys=True) or (
        type(a) in (int, float) and type(b) in (int, float) and a == b)


def date_changes(path=None, folder=None, when=None):
    """Date the keys of settings.json that changed since the last stamp (see CHANGED); `when`
    defaults to the file's modification time. {key: time} of every key, or None when the file is
    missing or does not parse (nothing dated then)."""
    path = Path(path or DRIFT_SETTINGS)
    # changed.json's own lock, not settings.json's: a stamp only reads settings.json (written whole,
    # atomically), and holding its lock would hold up the settings app's next write.
    mine = changed_file(path, folder)
    with drift_lock(mine.parent / ".changed.lock"):
        store, _ = load_store(path)
        if store is None or not path.exists():
            return None
        now = flat_store(store)
        old = read_changed(path, folder)
        if old is None:
            new = {"seen": now, "at": {k: 0 for k in now}}
        else:
            if when is None:
                when = path.stat().st_mtime
            at = dict(old["at"])
            for k in set(now) | set(old["seen"]):
                if k not in now or k not in old["seen"] or not same(now[k], old["seen"][k]):
                    at[k] = when
            new = {"seen": now, "at": at}
        if new != old:
            write_atomic(mine, json.dumps(new, indent=1, ensure_ascii=False, sort_keys=True) + "\n")
        return new["at"]


def lock_of(path):
    """The lock beside a settings.json (~/.config/drift/.lock for the real one)."""
    return Path(path).parent / LOCK.name


def newest_good(folder=None):
    """The newest kept version that parses: (number for `restore`, path, when) or None."""
    for n, (f, when) in enumerate(versions(folder), 1):
        try:
            if parse_store(f.read_text()) is not None:
                return n, f, when
        except OSError:
            continue
    return None


def describe(f, when):
    try:
        store = parse_store(f.read_text())
    except OSError:
        store = None
    if store is None:
        what = "does not parse"
    else:
        n = len(store) - ("$version" in store)
        what = f"{n} settings group{'' if n == 1 else 's'}"
    return f"{time.strftime('%Y-%m-%d %H:%M:%S', time.localtime(when))}  {what}"


def changed_groups(a, b):
    """The settings groups (store ids) that differ between two stores; [] when one is None."""
    if a is None or b is None:
        return []
    return sorted(k for k in set(a) | set(b) if k != "$version" and a.get(k) != b.get(k))


def listing(path=None, folder=None):
    """The kept versions for `restore --json`, newest first. `changed`: the groups the write
    after it changed (against the next newer version, the newest against settings.json now)."""
    path, folder = path or DRIFT_SETTINGS, folder or VERSIONS
    try:
        after = parse_store(path.read_text()) if path.exists() else {}
    except OSError:
        after = None
    out = []
    for n, (f, when) in enumerate(versions(folder), 1):
        try:
            store = parse_store(f.read_text())
        except OSError:
            store = None
        out.append({"n": n, "when": int(when), "file": f.name, "good": store is not None,
                    "groups": len(store) - ("$version" in store) if store is not None else 0,
                    "changed": changed_groups(store, after)})
        if store is not None:
            after = store
    return out


def put_back(text, path, folder, what):
    """Replace settings.json with `text` (it parses), the file it replaces kept first."""
    with drift_lock(lock_of(path)):
        old = path.read_text() if path.exists() else ""
        if old == text:
            report("ok", f"{rel(path)} is already {what}")
            return 0
        if old:
            kept = keep_version(old, folder=folder, gap=0)
            if kept is None and parse_store(old) is None:
                # Not a good version, but someone's file: kept beside them, not listed.
                broken = keep_broken(old, folder=folder)
                if broken:
                    report("ok", f"the unreadable file is kept as {rel(broken)}")
        write_atomic(path, text)
    report("ok", f"{rel(path)} is {what} again; running parts read it live, and what other programs read follows")
    return 0


def restore_good(rest, path, folder):
    """`restore good [<text>]`: <text> when it is a settings object, else the newest good version."""
    given = parse_store(rest[0]) if rest else None
    if given is not None:
        # The settings app's copy has no "$version": the file's stamp stays.
        now = parse_store(path.read_text()) if path.exists() else None
        text = store_text(given, given.get("$version") if "$version" in given else stamp_of(now or {}))
        return put_back(text, path, folder, "the last version the settings app read")
    good = newest_good(folder)
    if good is None:
        report("FAIL", f"no good version of {rel(path)} kept yet")
        return 1
    n, f, when = good
    return put_back(f.read_text(), path, folder, f"version {n} ({describe(f, when)})")


def restore(rest, path=None, folder=None):
    """`drift settings restore`: list the versions; with <n>, put that one back. The
    file it replaces is kept first, so a restore can be undone the same way."""
    path, folder = path or DRIFT_SETTINGS, folder or VERSIONS
    if rest[:1] == ["--json"]:
        print(json.dumps(listing(path, folder)))
        return 0
    if rest[:1] == ["good"]:
        rest = rest[1:]
        if rest[:1] == ["--"]:
            rest = rest[1:]
        return restore_good(rest, path, folder)
    have = versions(folder)
    if not rest:
        if not have:
            report("ok", f"no older versions of {rel(path)} kept yet ({rel(folder)})")
            return 0
        print(f"older versions of {rel(path)} in {rel(folder)}, newest first:")
        for n, (f, when) in enumerate(have, 1):
            print(f"  {n:2}  {describe(f, when)}")
        print("put one back: drift settings restore <n>")
        return 0
    try:
        n = int(rest[0])
        f, when = have[n - 1] if n >= 1 else ()
    except (ValueError, IndexError):
        report("FAIL", f"no version {rest[0]!r}: pick 1 to {len(have)} (`drift settings restore` lists them)" if have else f"no older versions of {rel(path)} kept yet")
        return 2
    text = f.read_text()
    if parse_store(text) is None:
        report("FAIL", f"version {n} ({f.name}) does not parse; pick another")
        return 1
    return put_back(text, path, folder, f"version {n} ({describe(f, when)})")


def page_id(reg, name):
    """A store id (driftTime), a part id (time) or the page's name (Windows) -> the page id (the store id); "" for the default page.
    `widget:<folder>` (a drop-in widget's page) and the names of pages that went into another
    (`widgets`) and the first login's page (`welcome`) pass as they are: the app knows where they are now (surfaces/settings/nav.js `moved`)."""
    if name in ("widgets", "welcome") or name.startswith("widget:"):
        return name
    for p in all_parts(reg):
        if name in (p.get("store"), p["id"]) and p.get("store"):
            return p["store"]
    # The name the page shows, case ignored (`drift settings windows`).
    for p in all_parts(reg):
        if p.get("store") and name.lower() in (p.get("name", "").lower(), p.get("pageName", "").lower()) and name:
            return p["store"]
    return None if name else ""


def request_file():
    return runtime_dir() / "drift/settings/open"


def applied(code):
    """After a restore or a prune that wrote: the files other programs read follow."""
    if code == 0:
        from .apply import apply
        apply(reload=True, if_changed=True)
    return code


def open_settings(reg, rest):
    if rest[:1] == ["restore"]:
        code = restore(rest[1:])
        return applied(code) if rest[1:2] and rest[1] != "--json" else code
    if rest[:1] == ["prune"]:
        code = prune(rest[1:], reg)
        return code if "--dry-run" in rest else applied(code)
    if rest[:1] == ["get"]:
        return get(rest[1:])
    if rest[:1] == ["stamp"]:
        # The settings app after its write, and the sync before it reads.
        path = Path(rest[2]) if rest[1:2] == ["--file"] and len(rest) > 2 else None
        at = date_changes(path)
        if "--json" in rest:
            print(json.dumps(at or {}, indent=1, sort_keys=True))
        return 0
    if rest[:1] == ["keep"]:
        # The settings app's writer: the file's text before its write, or text that does not parse,
        # which it refused to write over (kit/qs/DriftSettings.qml).
        text = rest[1] if len(rest) > 1 else ""
        keep_version(text) or keep_broken(text)
        return 0
    page = page_id(reg, rest[0] if rest else "")
    if page is None:
        report("FAIL", f"no settings page {rest[0]!r} (a part id like time, or its store id like driftTime)")
        return 2
    # Words after the page: the row they find on it, ringed.
    words = " ".join(w for w in rest[1:] if w.strip()) if page else ""
    if not LIVE:
        # A sandbox (DRIFT_HOME, the self-test) never starts the real app.
        report("ok", f"would open {page or 'the settings'}" + (f" at {words!r}" if words else ""))
        return 0
    code, out = run(["systemctl", "--user", "is-active", UNIT])
    if out.strip() == "active":
        # Running: switch the page and bring the window forward.
        call = ["find", page, words] if words else ["open", page]
        code, out = run(["qs", "-c", "settings", "ipc", "call", "settings", *call], 10)
        if code:
            report("FAIL", f"{UNIT} runs but did not answer: {out.strip()[:200]}")
        return 1 if code else 0
    # Not running: leave the page where the app looks at start, then start it.
    f = request_file()
    f.parent.mkdir(parents=True, exist_ok=True)
    f.write_text(page + ("\n" + words if words else ""))
    code, out = run(["systemctl", "--user", "start", UNIT], 20)
    if code:
        report("FAIL", f"could not start {UNIT}: {out.strip()[:200]} (`drift install`?)")
    return 1 if code else 0


# Key migrations. A part declares in its part.json how keys of settings.json moved, next to its
# defaults.js: a "migrations" list, applied in order by `drift migrate` (the one place that writes
# them, through write_settings, so the file before is kept):
#   {"from": "showTitle", "to": "display", "values": {"true": "full", "false": "compact"}}
#   {"from": "latitude", "to": "driftRegion.latitude"}       another store
#   {"from": "driftServices.useFahrenheit", "to": "fahrenheit"}  into this part's store
#   {"from": "position", "values": {"middle": "center"}}     only the value changes
#   {"from": "dayTemp", "removed": true}
#   {"from": "lidClosed", "to": "lidUndocked", "keep": true}  copied: the old key stays and is still read
# A bare key is in the part's own store, `<store>.<key>` in another. `values` maps the stored value
# (a text as is, anything else as JSON: true -> "true", 12 -> "12") to the new one; values it does
# not name carry over unchanged; "*" names every other text (only with `to` another key), and "*" in
# its result is that text: {"": "focused", "*": ["*"]} puts a name into a list. A move never
# overwrites: where the new key is already set, the old one just goes. Each step only acts while its old key is there, so a second run changes nothing;
# `drift lint` keeps that true (an old key is no longer read, a value map's results are none of its
# inputs, no chain loops).
# A `keep` step seeds a new setting from an old one that stays (a setting split in two): it copies
# only while the new key is unset, so a second run, or a value set later, is left alone.
# A `pin` step keeps a machine on a default that changed: {"from": "kbLayout", "pin": "de"}
# writes "de" into a settings.json that lacks the key, once per machine (PINS in the state folder
# remembers it, so a later reset to the new default stays). A home without settings.json when
# `drift install` or `drift migrate` first sees it starts on the new defaults: no pin runs there.
# A `list` step turns a list stored as comma text into an array: {"from": "hideTitles",
# "list": true} makes "Lunch, Standup" ["Lunch", "Standup"] and "," (an emptied list) []; JSON text
# of an array (the drive picks) becomes that array; "" (the default)
# and an array stay as they are. Readers take both forms meanwhile (helpers.as_list, kit/qs/settings.js).
#
# The stamp: settings.json's "$version" is the highest numbered step `drift migrate` has run
# on it. A newer step carries `"step": <n>`, one counter for the whole repo (the next
# free number, from FIRST_STEP; lint holds them unique and without gaps above MIGRATION_FLOOR). The
# steps before it carry none and count as STEP_BASE: "$version" 1 (the constant every file had) or
# none means none of them is known to have run. `drift migrate` runs the steps above the stamp (the
# unnumbered ones while it is below STEP_BASE) and then stamps the checkout's level, never lower; a
# second run runs nothing. Every writer keeps the stamp it read. A file stamped above the checkout's
# level was migrated by a newer Drift: `drift settings prune` refuses it, `drift doctor` warns.
# A step may be deleted (and its old key read again) once its number is at or below MIGRATION_FLOOR,
# raised by hand when every machine's `drift doctor` shows a stamp at or above it (the unnumbered
# steps: once it reaches STEP_BASE). A file stamped below the floor gets a FAIL from `drift migrate`.
# `pin` steps have their own record (pins.json) and no number.
#
# A `bool` step: {"from": "windowResults", "to": "windows", "bool": true} turns a count that
# became a switch into one: a number (or a text that is one) becomes n > 0, a bool stays, anything
# else carries over. With or without `to`; not with `values` or `nearest`.
MIGRATION_FIELDS = {"from", "to", "values", "removed", "keep", "nearest", "pin", "list", "step", "bool"}
STEP_BASE = 2
FIRST_STEP = STEP_BASE + 1
MIGRATION_FLOOR = 1


def stamp_of(store):
    """settings.json's stamp: its "$version" when that is a whole number of at least 1, else 1."""
    v = store.get("$version") if isinstance(store, dict) else None
    return v if isinstance(v, int) and not isinstance(v, bool) and v >= 1 else 1


def checkout_level(migrations):
    """The stamp this checkout's steps bring a file to: the highest step number (STEP_BASE when
    none is numbered yet)."""
    return max([STEP_BASE] + [m["step"] for m in migrations if m.get("step")])


def due_migrations(migrations, stamp):
    """The steps a file stamped `stamp` still needs: the numbered ones above it, the unnumbered ones
    while it is below STEP_BASE. `pin` steps stay in (run_pins has their own record)."""
    return [m for m in migrations if "pin" in m or (m["step"] > stamp if m.get("step") else stamp < STEP_BASE)]


def older_than_floor(store, floor=None):
    """The line for a file stamped below MIGRATION_FLOOR (steps it needs are gone), or None."""
    floor = MIGRATION_FLOOR if floor is None else floor
    stamp = stamp_of(store)
    if stamp >= floor:
        return None
    return (f"was last migrated at step {stamp}, and the steps up to {floor} are gone from this checkout: "
            "run `drift migrate` from an older Drift first (docs/SETTINGS.md, Migration steps)")


def newer_than_checkout(store, migrations):
    """The line for a file stamped above this checkout's level, or None."""
    stamp, level = stamp_of(store), checkout_level(migrations)
    if stamp <= level:
        return None
    return f"is from a newer Drift (step {stamp}, this checkout knows {level}): update this checkout first"



def split_ref(ref, own):
    """"key" or "<store>.<key>" -> (store, key); a bare key is in `own`."""
    store, _, key = str(ref).rpartition(".")
    return (store or own, key)


def ref_name(store, key):
    return f"{store}.{key}"


def declared_migrations(reg):
    """Every part's migrations in registry order, resolved: [{"part", "from": (store, key),
    "to": (store, key) or None, "values": {} or None, "removed": bool, "step": its number or 0}].
    A step whose shape is wrong is left out here; `drift lint` names it."""
    out = []
    for p in all_parts(reg):
        steps = p.get("migrations")
        if not isinstance(steps, list):
            continue
        for m in steps:
            if migration_shape(m, p):
                continue
            src = split_ref(m["from"], p.get("store"))
            step = m.get("step", 0)
            if "pin" in m:
                out.append({"part": p["id"], "from": src, "to": src, "values": None, "nearest": None,
                            "removed": False, "keep": False, "pin": m["pin"], "step": 0})
                continue
            if "list" in m:
                out.append({"part": p["id"], "from": src, "to": src, "values": None, "nearest": None,
                            "removed": False, "keep": False, "list": True, "step": step})
                continue
            out.append({"part": p["id"], "from": src,
                        "to": None if m.get("removed") else split_ref(m.get("to", m["from"]), p.get("store")),
                        "values": m.get("values"), "nearest": m.get("nearest"), "removed": bool(m.get("removed")), "keep": bool(m.get("keep")),
                        "step": step, **({"bool": True} if m.get("bool") else {})})
    return out


def migration_shape(m, p):
    """What is wrong with one declared step, or "" (lint reports it)."""
    if not isinstance(m, dict):
        return "a step is an object"
    extra = sorted(set(m) - MIGRATION_FIELDS)
    if extra:
        return f"unknown fields {', '.join(extra)}"
    if not isinstance(m.get("from"), str) or not m["from"]:
        return "needs `from`, a key"
    if "step" in m:
        if "pin" in m:
            return "a `pin` step has no `step` number (pins.json records it)"
        if not isinstance(m["step"], int) or isinstance(m["step"], bool) or m["step"] < FIRST_STEP:
            return f"`step` is a whole number from {FIRST_STEP} (the next free one, docs/SETTINGS.md)"
        m = {k: v for k, v in m.items() if k != "step"}
    if "pin" in m:
        if set(m) != {"from", "pin"}:
            return "`pin` goes alone with `from`"
        if not p.get("store") and "." not in m["from"]:
            return "the part has no store: name keys as <store>.<key>"
        return ""
    if "list" in m:
        if set(m) != {"from", "list"} or m["list"] is not True:
            return "`list: true` goes alone with `from`"
        if not p.get("store") and "." not in m["from"]:
            return "the part has no store: name keys as <store>.<key>"
        return ""
    if "removed" in m:
        if m["removed"] is not True or "to" in m or "values" in m:
            return "`removed: true` goes alone with `from`"
        if not p.get("store") and "." not in m["from"]:
            return "the part has no store: name keys as <store>.<key>"
        return ""
    if "bool" in m and (m["bool"] is not True or "values" in m or "nearest" in m):
        return "`bool: true` goes with `from` and `to` only (no `values`, no `nearest`)"
    if "keep" in m and (m["keep"] is not True or not isinstance(m.get("to"), str) or split_ref(m["to"], p.get("store")) == split_ref(m["from"], p.get("store"))):
        return "`keep: true` needs `to`, another key"
    if "to" not in m and "values" not in m and "bool" not in m:
        return "needs `to`, `values`, `bool: true` or `removed: true`"
    if "to" in m and (not isinstance(m["to"], str) or not m["to"]):
        return "`to` is a key"
    if "values" in m and not isinstance(m["values"], dict):
        return "`values` is an object {old value: new value}"
    if "*" in (m.get("values") or {}) and split_ref(m.get("to", m["from"]), p.get("store")) == split_ref(m["from"], p.get("store")):
        return "`values` with \"*\" needs `to`, another key"
    if "nearest" in m and (not isinstance(m["nearest"], dict) or not m["nearest"] or "to" not in m
                           or not all(isinstance(n, (int, float)) and not isinstance(n, bool) for n in m["nearest"].values())):
        return "`nearest` is an object {new value: number} and needs `to`"
    if not p.get("store") and not all("." in r for r in (m["from"], m.get("to", "."))):
        return "the part has no store: name keys as <store>.<key>"
    return ""


def value_key(v):
    """How a stored value is looked up in a `values` map: a text as is, the rest as JSON."""
    return v if isinstance(v, str) else json.dumps(v)


def as_switch(v):
    """A `bool` step's value: a number (or a text that is one) is n > 0; anything else as it is."""
    if isinstance(v, bool):
        return v
    try:
        return float(v) > 0
    except (TypeError, ValueError):
        return v


def map_value(v, values, nearest=None):
    """`v` through a step's `values` map ("*": any other text, itself where the result says "*");
    a number with `nearest` ({new value: number}) becomes the value whose number is closest (an old
    percent slider to Small / Normal / Large; a tie goes to the first)."""
    if values:
        k = value_key(v)
        if k in values:
            return values[k]
        if "*" in values and isinstance(v, str):
            other = values["*"]
            return [v if x == "*" else x for x in other] if isinstance(other, list) else v if other == "*" else other
    if nearest and not isinstance(v, bool):
        try:
            n = float(v)
        except (TypeError, ValueError):
            return v
        return min(nearest, key=lambda name: abs(nearest[name] - n))
    return v


def convert(v, m):
    """A value through step `m`: its `bool`, else its `values` and `nearest`."""
    return as_switch(v) if m.get("bool") else map_value(v, m["values"], m.get("nearest"))


def apply_step(store, m):
    """One step on `store` (the whole settings object, changed in place): a line saying what it
    did, or None when its old key is not there (or it would change nothing). A pin acts in
    run_pins only."""
    if "pin" in m:
        return None
    (fs, fk), to = m["from"], m["to"]
    src = store.get(fs)
    if not isinstance(src, dict) or fk not in src:
        return None
    old = ref_name(fs, fk)
    if m.get("list"):
        if not isinstance(src[fk], str) or src[fk] == "":
            return None
        new = as_list(src[fk])
        done = f"{old}: {json.dumps(src[fk])} -> {json.dumps(new)}"
        src[fk] = new
        return done
    if m["removed"]:
        del src[fk]
        done = f"{old} removed"
    elif to == (fs, fk):
        new = convert(src[fk], m)
        if new == src[fk]:
            return None
        done = f"{old}: {json.dumps(src[fk])} -> {json.dumps(new)}"
        src[fk] = new
    else:
        dst = src if to[0] == fs else store.setdefault(to[0], {})
        if not isinstance(dst, dict):
            return None
        if m.get("keep"):
            if to[1] in dst:
                return None
            dst[to[1]] = convert(src[fk], m)
            return f"{old} copied to {ref_name(*to)}" + (f" ({json.dumps(src[fk])} -> {json.dumps(dst[to[1]])})" if dst[to[1]] != src[fk] else "")
        value = src.pop(fk)
        if to[1] in dst:
            done = f"{old} dropped, {ref_name(*to)} is already set"
        else:
            dst[to[1]] = convert(value, m)
            done = f"{old} -> {ref_name(*to)}" + (f" ({json.dumps(value)} -> {json.dumps(dst[to[1]])})" if dst[to[1]] != value else "")
    if not src and (to is None or to[0] != fs):
        # The last key of a store moved out: the empty store goes too.
        del store[fs]
    return done


def run_migrations(store, migrations):
    """Every step on `store` (changed in place), in order, again until nothing moves (a chain
    declared across parts in any order still ends at its last key): the lines saying what changed."""
    done = []
    for _ in range(len(migrations) + 1):
        now = [d for d in (apply_step(store, m) for m in migrations) if d]
        if not now:
            break
        done += now
    return done


def pin_id(m):
    return ref_name(*m["from"])


def run_pins(store, migrations, done):
    """The `pin` steps not in `done` (a set of pin ids, added to): each writes its value where the
    key is absent. The lines saying what changed."""
    out = []
    for m in migrations:
        if "pin" not in m or pin_id(m) in done:
            continue
        done.add(pin_id(m))
        (fs, fk) = m["from"]
        group = store.setdefault(fs, {})
        if not isinstance(group, dict) or fk in group:
            continue
        group[fk] = m["pin"]
        out.append(f"{pin_id(m)} kept at {json.dumps(m['pin'])} (the default changed)")
    return out


def step_problems(migrations, floor=None):
    """The step numbers: each used once, and none missing above `floor` (MIGRATION_FLOOR)
    up to the highest (a step may go only once the floor has passed it)."""
    floor = MIGRATION_FLOOR if floor is None else floor
    out, seen = [], {}
    for m in migrations:
        n = m.get("step")
        if not n:
            continue
        if n in seen:
            out.append(f"parts/{m['part']}/part.json migrations, from {ref_name(*m['from'])}: step {n} is taken (also parts/{seen[n]}); the next free one is {checkout_level(migrations) + 1}")
        else:
            seen[n] = m["part"]
    for n in range(max(floor, STEP_BASE) + 1, checkout_level(migrations)):
        if n not in seen:
            out.append(f"migration step {n} is missing: a step may go only once MIGRATION_FLOOR "
                       f"(bin/drift_lib/settings.py, now {floor}) is at or above its number")
    return out


def migration_problems(migrations, known, floor=None):
    """What lint fails on in resolved `migrations` (declared_migrations), with `known` the keys each
    store is read with ({store: set}). Old keys must no longer be read (or a run would take the
    user's value every time); a chain of moves ends at a key that is read and never loops; a value
    map that keeps the key gives no value that it maps again; the step numbers (step_problems)."""
    out = step_problems(migrations, floor)
    by_from = {}
    # A key has one move or value map; a `pin` and a `list` step may join it (kbLayout has both).
    side = {}
    for m in migrations:
        where = f"parts/{m['part']}/part.json migrations, from {ref_name(*m['from'])}"
        kind = "pin" if "pin" in m else "list" if m.get("list") else ""
        if kind:
            if (m["from"], kind) in side:
                out.append(f"{where}: declared twice (also in parts/{side[(m['from'], kind)]['part']})")
                continue
            side[(m["from"], kind)] = m
        elif m["from"] in by_from:
            out.append(f"{where}: declared twice (also in parts/{by_from[m['from']]['part']})")
            continue
        else:
            by_from[m["from"]] = m
        fs, fk = m["from"]
        same = m["to"] == m["from"]
        if "pin" in m:
            if fk not in known.get(fs, ()):
                out.append(f"{where}: pins a key that is not read")
        elif m.get("list"):
            if fk not in known.get(fs, ()):
                out.append(f"{where}: a list step on a key that is not read")
        elif same:
            if fk not in known.get(fs, ()):
                out.append(f"{where}: a value map on a key that is not read")
            looped = sorted(set(value_key(v) for v in (m["values"] or {}).values()) & set(m["values"] or {}))
            if looped:
                out.append(f"{where}: {', '.join(looped)} is mapped and a result too (a second run would change it again)")
        elif fk in known.get(fs, ()) and not m.get("keep"):
            out.append(f"{where}: {fk} is still read from {fs} (in defaults.js); an old key must be gone")
    for m in migrations:
        if m["removed"] or m["to"] == m["from"]:
            continue
        seen, ref = [m["from"]], m["to"]
        while ref in by_from and not by_from[ref]["removed"] and by_from[ref]["to"] != ref:
            if ref in seen:
                break
            seen.append(ref)
            ref = by_from[ref]["to"]
        where = f"parts/{m['part']}/part.json migrations, from {ref_name(*m['from'])}"
        if ref in seen:
            out.append(f"{where}: the moves loop ({' -> '.join(ref_name(*r) for r in seen + [ref])})")
        elif ref in by_from and by_from[ref]["removed"]:
            out.append(f"{where}: ends at {ref_name(*ref)}, which is removed")
        elif ref[1] not in known.get(ref[0], ()):
            out.append(f"{where}: {ref_name(*ref)} is not a key of that store's defaults.js")
    return out


# Shared or this machine's: a key is shared between machines by `drift settings sync`
# unless its part names it in part.json `machineKeys` (monitors, the lid, paths, the bar's layout);
# `["*"]` keeps the whole store on this machine. driftServices and drop-in widgets are shared.
def machine_keys(reg=None):
    """{store id: the keys that stay on this machine} for the stores with any; "*" = all of them."""
    from .registry import registry
    return {p["store"]: set(p["machineKeys"]) for p in all_parts(reg or registry()) if p.get("store") and p.get("machineKeys")}


def is_machine(store_id, key, machine):
    """Whether `store_id`.`key` stays on this machine (`machine` from machine_keys); `$version` and
    anything else that is no store's key are not settings to share either."""
    if store_id.startswith("$"):
        return True
    own = machine.get(store_id, set())
    return "*" in own or key in own


def split_store(store, machine):
    """settings.json's object as two: (shared, this machine's), each {store: {key: value}}; a
    store's group that is no object stays on this machine whole."""
    shared, mine = {}, {}
    for sid, group in (store or {}).items():
        if not isinstance(group, dict):
            mine[sid] = group
            continue
        for k, v in group.items():
            (mine if is_machine(sid, k, machine) else shared).setdefault(sid, {})[k] = v
    return shared, mine


# driftServices's keys and defaults (read by kit/services/ServiceSettings.qml).
SERVICE_DEFAULTS = KIT / "services/defaults.js"


def part_keys(reg):
    """{store id: the keys something reads} for the repo's stores: each part's defaults.js (a bar
    widget's base `display` too) and driftServices."""
    out = {}
    for p in all_parts(reg):
        if p.get("store"):
            d = read_defaults(defaults_of(p))[0] or {}
            out[p["store"]] = set(d) | ({"display"} if p.get("kind") == "widget" else set())
    out["driftServices"] = set(read_defaults(SERVICE_DEFAULTS)[0] or {})
    return out


def known_keys(reg, widgets=None):
    """part_keys plus the user's drop-in widgets (`widget:<folder>` in `widgets`, default
    ~/.config/drift/widgets): None for one whose defaults.js does not parse (its keys are not checked)."""
    out = part_keys(reg)
    folder = USER_WIDGETS if widgets is None else widgets
    for d in sorted(folder.glob("*")) if folder.is_dir() else []:
        if d.is_dir():
            defaults = read_defaults(d / "defaults.js")[0]
            out[f"widget:{d.name}"] = None if defaults is None else set(defaults) | {"display"}
    return out


def pending_migrations(store, migrations):
    """What `drift migrate` would still change in `store` (left as it is): its lines. Only the
    steps above its stamp (due_migrations)."""
    return run_migrations(copy.deepcopy(store), due_migrations(migrations, stamp_of(store)))


def unread_keys(store, known, migrations=()):
    """What in `store` nothing reads: ["<store>"] for a whole group no part has, "<store>.<key>"
    for a key its part does not read. An old key a migration still moves is not listed."""
    pending = {m["from"] for m in migrations}
    out = []
    for sid, group in store.items():
        if sid == "$version":
            continue
        if sid not in known:
            if not (isinstance(group, dict) and group and all((sid, k) in pending for k in group)):
                out.append(sid)
            continue
        keys = known[sid]
        if keys is None or not isinstance(group, dict):
            continue
        out += [ref_name(sid, k) for k in group if k not in keys and (sid, k) not in pending]
    return out


def prune(rest, reg, path=None, folder=None, widgets=None):
    """`drift settings prune [--dry-run]`: run the key migrations, then remove what no part reads
    (unread_keys) from settings.json, in one write that keeps the file before it."""
    path = path or DRIFT_SETTINGS
    with drift_lock(lock_of(path)):
        return prune_locked(rest, reg, path, folder, widgets)


def prune_locked(rest, reg, path, folder, widgets):
    if not path.exists():
        report("ok", f"no {rel(path)} yet: nothing to prune")
        return 0
    store = parse_store(path.read_text())
    if store is None:
        report("FAIL", f"{rel(path)} does not parse; `drift settings restore` puts a good version back")
        return 1
    migrations = declared_migrations(reg)
    newer = newer_than_checkout(store, migrations) or older_than_floor(store)
    if newer:
        # Its keys this checkout does not know are no leftovers.
        report("FAIL", f"{rel(path)} {newer}; nothing pruned")
        return 1
    moved = run_migrations(store, due_migrations(migrations, stamp_of(store)))
    gone = unread_keys(store, known_keys(reg, widgets), migrations)
    if not moved and not gone:
        report("ok", f"{rel(path)}: every key is read by a part")
        return 0
    for line in moved:
        print(f"  migrate  {line}")
    for ref in gone:
        print(f"  remove   {ref}")
    if "--dry-run" in rest:
        report("ok", "nothing written (--dry-run); `drift settings prune` does it")
        return 0
    for ref in gone:
        sid, _, key = ref.partition(".")
        if key:
            del store[sid][key]
        else:
            del store[sid]
    write_settings(store, path, folder)
    report("ok", f"{rel(path)}: {len(moved)} moved, {len(gone)} removed; `drift settings restore 1` undoes it")
    return 0
