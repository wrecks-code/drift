"""`drift uninstall [--dry-run] [--purge]`: the way back from `drift install`.

Stops and disables Drift's units, removes exactly the links install made into this checkout (the
same install map, plus any other link into it under the install folders), the files `drift apply`
and `drift install` generated, and Drift's enablement links (`*.wants/`). What Drift changed outside its own folders is as before
again (originals.py): GTK's, Qt's, Ghostty's and hyprtoolkit's colours, the desktop settings and the
`require("drift")` line `drift setup` added. It leaves the settings
and the state (~/.config/drift, ~/.local/state/drift) unless --purge, and says what else stays:
the packages, the checkout, the backups, Drift's login screen and the system setting. --dry-run lists what it would do."""
import filecmp
import os
import shutil
from pathlib import Path

from . import greeter, originals, partlua
from .apply import generators
from .common import rel, report, run
from .helpers import loads_drift
from .install import PORTALS_DIR, PORTALS_TEMPLATE, into_repo, thp_dropin, thp_units
from .paths import BACKUPS, CONFIG_HOME, DATA_HOME, DRIFT_CACHE, DRIFT_CONFIG, DRIFT_STATE, HOME, HYPR, LIVE, QS_HOME, REPO, UNITS, USER_WIDGETS, home_path
from .registry import active_parts, all_parts, install_map, registry, system_unit
from .setup import SYSCTL_FILE

UNIT_SUFFIXES = (".service", ".target", ".timer", ".socket", ".path")


def own_links(reg):
    """(link, repo path) of every link install made that is there now and points into this checkout:
    the install map of every part, the MemoryTHP drop-ins, and any other link into the checkout in
    the folders install links into (a part removed since, a checkout that moved)."""
    found = {}
    for p in all_parts(reg):
        for h, r in install_map(p).items():
            found[home_path(h)] = r
    for unit in thp_units():
        r, h = thp_dropin(unit)
        found[home_path(h)] = r
    folders = [QS_HOME, UNITS, HOME / ".local/bin", USER_WIDGETS, HYPR]
    folders += [d for d in HYPR.rglob("*") if d.is_dir() and not d.is_symlink()] if HYPR.is_dir() else []
    folders += [d for d in UNITS.glob("*.service.d") if d.is_dir()] if UNITS.is_dir() else []
    for d in folders:
        if d.is_dir():
            for l in d.iterdir():
                if l.is_symlink() and l not in found:
                    found[l] = os.readlink(l)
    return [(l, r) for l, r in found.items() if l.is_symlink() and into_repo(l, os.readlink(l))]


def unit_names(links):
    """The unit files among the links (directly in the user unit folder)."""
    return sorted(l.name for l, _ in links if l.parent == UNITS and l.name.endswith(UNIT_SUFFIXES))


def enablement_links(units):
    """The `*.wants/` and `*.requires/` links that enable one of `units` (what `systemctl enable` made)."""
    if not UNITS.is_dir():
        return []
    return sorted(l for d in UNITS.iterdir() if d.is_dir() and d.name.endswith((".wants", ".requires"))
                  for l in d.iterdir() if l.is_symlink() and l.name in units)


def generated():
    """The files `drift apply` and `drift install` wrote that are there now: each apply.py's files and
    parts.lua in ~/.config/drift, and the portal configuration while it is Drift's unchanged."""
    files = [partlua.path()]
    for _, _, mod in generators():
        files += [DRIFT_CONFIG / f for f in (mod.FILES if hasattr(mod, "FILES") else (mod.FILE,))]
    portals = home_path(PORTALS_DIR) / "hyprland-portals.conf"
    if portals.is_file() and filecmp.cmp(portals, REPO / PORTALS_TEMPLATE, shallow=False):
        files.append(portals)
    return [f for f in dict.fromkeys(files) if f.is_file() and not f.is_symlink()]


def drop_empty(folders):
    """The folders install made for its links and files go when nothing is left in them; the home's
    base folders and Drift's own (--purge) stay."""
    keep = {HOME, CONFIG_HOME, DATA_HOME, HOME / ".local", HOME / ".local/bin", DRIFT_CONFIG}
    for d in folders:
        while d not in keep and d.is_relative_to(HOME) and d.is_dir() and not d.is_symlink() and not any(d.iterdir()):
            d.rmdir()
            d = d.parent


def uninstall(dry_run=False, purge=False):
    reg = registry()
    links = own_links(reg)
    # A package's own unit that `drift setup` enabled for a part that is on (cliphist on Arch).
    packaged = [f"{u}.service" for p in active_parts(reg) for u in p.get("fallbackUnits", []) if system_unit(u)]
    units = sorted(set(unit_names(links) + packaged))
    say = "would have " if dry_run else ""
    if units:
        if dry_run:
            report("ok", "would stop and disable: " + " ".join(units))
        elif LIVE:
            # Stopped first: `disable` takes a linked unit's file itself away, and then there is
            # nothing left to stop by name. A template (drift-failed@) is no unit to stop.
            code, out = run(["systemctl", "--user", "stop", *[u for u in units if "@." not in u]], timeout=120)
            code2, out2 = run(["systemctl", "--user", "disable", *units], timeout=120)
            report("ok" if code == code2 == 0 else "WARN", f"stopped and disabled {len(units)} units"
                   + ("" if code == code2 == 0 else f": {((out if code else '') + (out2 if code2 else '')).strip()[:300]}"))
        else:
            report("ok", f"not live, skipped: systemctl --user disable --now {' '.join(units)}")
    for l in enablement_links(set(units)):
        if not dry_run:
            l.unlink(missing_ok=True)
        report("ok", f"{say}removed {rel(l)} (enabled {l.name})")
    for l, r in sorted(links):
        if not dry_run:
            l.unlink(missing_ok=True)
        report("ok", f"{say}removed {rel(l)} -> {r}")
    files = generated()
    for f in files:
        if not dry_run:
            f.unlink()
        report("ok", f"{say}removed {rel(f)} (generated)")
    changed, folders = originals.put_back(dry_run)
    if not dry_run:
        drop_empty([x.parent for x in [l for l, _ in links] + files] + folders)
    if purge:
        for d in (DRIFT_CONFIG, DRIFT_STATE, DRIFT_CACHE):
            if d.is_dir():
                if not dry_run:
                    shutil.rmtree(d)
                report("ok", f"{say}removed {rel(d)} (--purge)")
    if LIVE and not dry_run:
        run(["systemctl", "--user", "daemon-reload"])
    left = [f"the checkout {REPO} (and its git hooks setting)", "the packages `drift deps` installed (`drift deps --json` names them)",
            f"the backups in {rel(BACKUPS)}", *changed,
            "the optional login session files under /usr/local, if you installed them (docs/INSTALL.md)"]
    # Before the checkout is deleted: the login screen has its own copy, but `off` is a command of Drift's.
    if greeter.uses_drift(greeter.default_session(greeter.config_text())[0]):
        left.insert(0, f"Drift's login screen, still in use: `{REPO}/bin/drift greeter off` brings the one before back (as root)")
    if Path(SYSCTL_FILE).is_file():
        left.append(f"the system setting {SYSCTL_FILE} (`sudo rm {SYSCTL_FILE}`)")
    if not purge:
        left.insert(0, f"your settings and state: {rel(DRIFT_CONFIG)}, {rel(DRIFT_STATE)} (--purge removes them)")
    for item in left:
        print(f"      left: {item}")
    if HYPR.is_dir() and loads_drift(HYPR) and not (dry_run and originals.load()["hyprland"]):
        report("WARN", f"{rel(HYPR)}: your config still loads Drift (`require(\"drift\")`): take that line out, or Hyprland stops there at its next start and loads nothing below it, your own keys included")
    report("ok", ("nothing changed (--dry-run)" if dry_run else f"uninstalled: {len(links)} links, {len(units)} units"))
