"""`drift migrate`: the parts' own key migrations (the "migrations" list in part.json,
docs/SETTINGS.md) on settings.json: renamed, moved and removed keys, in one write that
keeps the file before it (`drift settings restore`), then the `pin` steps this machine has not had.
A second run changes nothing."""
import json
import re
import shutil

from .common import load_json, rel, report
from .paths import BACKUPS, DRIFT_SETTINGS, DRIFT_STATE
from .registry import registry
from .helpers import write_atomic as write_text_atomic
from .settings import (checkout_level, declared_migrations, drift_lock, due_migrations, lock_of, load_store, older_than_floor,
                       pin_id, run_migrations, run_pins, stamp_of, write_settings)

# The `pin` steps (part.json migrations) this machine has had: each runs once (settings.py).
PINS = DRIFT_STATE / "pins.json"


# How many backups of one kind ~/.local/share/drift-backups keeps: the folders `drift theme`
# keeps the files it replaced in (theme-<stamp>/) and the archives older versions of `drift migrate`
# wrote (<what>-<stamp>.tgz). `drift install --replace`'s folders (<stamp>/, the user's own files that were in
# the way) are never removed.
KEEP_BACKUPS = 10
STAMPED = re.compile(r"^(?P<kind>.+)-(?P<stamp>\d{8}-\d{6})(?P<tgz>\.tgz)?$")


def prune_backups(keep=KEEP_BACKUPS, folder=None):
    """The newest `keep` of each kind stay, older ones go."""
    folder = folder or BACKUPS
    kinds = {}
    for f in sorted(folder.iterdir()) if folder.is_dir() else []:
        m = STAMPED.match(f.name)
        if not m or f.is_symlink() or (m["tgz"] and not f.is_file()) or (not m["tgz"] and (m["kind"] != "theme" or not f.is_dir())):
            continue
        kinds.setdefault(m["kind"] + (m["tgz"] or ""), []).append((m["stamp"], f))
    gone = 0
    for items in kinds.values():
        for _, f in sorted(items, reverse=True)[keep:]:
            shutil.rmtree(f) if f.is_dir() else f.unlink()
            gone += 1
    return gone


def pins_of(path):
    """The pins record of settings file `path`: PINS for the live one, a file beside any other (a
    test's), so a run on another file never marks the live machine as pinned."""
    return PINS if path == DRIFT_SETTINGS else path.with_name(path.stem + ".pins.json")


def pins_had(pins):
    data = load_json(pins)[0] if pins.exists() else None
    return set(data) if isinstance(data, list) else set()


def write_pins(had, pins):
    pins.parent.mkdir(parents=True, exist_ok=True)
    write_text_atomic(pins, json.dumps(sorted(had), indent=2) + "\n")


def settle_pins(reg=None, path=None, pins=None):
    """A home without settings.json starts on today's defaults: every `pin` step counts as had
    (`drift install` and `drift migrate` call it), so a store written later is never pinned."""
    path = path or DRIFT_SETTINGS
    if path.exists():
        return
    pins = pins or pins_of(path)
    steps = {pin_id(m) for m in declared_migrations(reg or registry()) if "pin" in m}
    had = pins_had(pins)
    if steps - had:
        write_pins(had | steps, pins)


def key_migrations(reg=None, path=None, folder=None, pins=None, dry_run=False):
    """The parts' declared key migrations on settings.json, in one write that keeps the file
    before it (`drift settings restore`). Only the steps above the file's stamp ("$version"),
    and of those only what an old key is still there for; then the stamp is raised to this
    checkout's level (never lowered), so a second run runs no step. Then the `pin` steps this
    machine has not had. `dry_run`: say what would change, write nothing."""
    path = path or DRIFT_SETTINGS
    pins = pins or pins_of(path)
    if not path.exists():
        if dry_run:
            report("ok", f"no {rel(path)} yet: nothing to migrate")
        else:
            settle_pins(reg, path, pins)
        return
    with drift_lock(lock_of(path)):
        have, problem = load_store(path)
        if have is None:
            report("FAIL", f"{rel(path)} {problem}; key migrations not run")
            return
        too_old = older_than_floor(have)
        if too_old:
            report("FAIL", f"{rel(path)} {too_old}; nothing migrated")
            return
        steps = declared_migrations(reg or registry())
        stamp = stamp_of(have)
        done = run_migrations(have, due_migrations(steps, stamp))
        had = pins_had(pins)
        before = set(had)
        done += run_pins(have, steps, had)
        # The stamp: this checkout's level, never lower (a newer Drift's file keeps its own).
        level = max(stamp, checkout_level(steps))
        if dry_run:
            report("ok", ("settings keys, not written (--dry-run; `drift migrate` does it): " + "; ".join(done))
                   if done else "settings keys: nothing to migrate")
            return
        if done or level != stamp:
            have["$version"] = level
            write_settings(have, path, folder)
        if had != before:
            write_pins(had, pins)
        if not done:
            return   # nothing to do says nothing
    report("ok", "settings keys: " + "; ".join(done) + " (`drift reload` for running parts)")


def migrate(dry_run=False):
    # One lock for all of it: every step below reads settings.json or session.json and writes it back.
    with drift_lock():
        migrate_locked(dry_run)


def migrate_locked(dry_run=False):
    # A store that is not an object of objects (`[]`, a group that is a string) is not touched: one FAIL,
    # nothing else runs on it.
    store, problem = load_store(DRIFT_SETTINGS)
    if store is None:
        report("FAIL", f"{rel(DRIFT_SETTINGS)} {problem}: nothing migrated; `drift settings restore` lists the kept versions")
        return
    key_migrations(dry_run=dry_run)
