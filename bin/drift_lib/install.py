"""`drift install`: link parts into $HOME."""
import os
import pwd
import re
import shutil
import sys
import time
from pathlib import Path

from . import common, hypr
from .apply import apply, missing, systemctl, write_parts_lua
from .common import rel, report, run
from .paths import BACKUPS, DRIFT_CONFIG, DRIFT_SETTINGS, HOME, HYPR, home_path, LIVE, QS_HOME, REPO, STATE_FILES, UNITS, USER_WIDGETS, WELCOME
from .migrate import settle_pins
from .registry import all_parts, install_map, installed_parts, linked, registry


def select_parts(reg, rest):
    if "--parts" in rest:
        want = set(rest[rest.index("--parts") + 1].split(",")) | {reg["core"]["id"]}
        unknown = want - {p["id"] for p in all_parts(reg)}
        if unknown:
            report("FAIL", "unknown parts: " + ", ".join(sorted(unknown)))
            return []
        return [p for p in all_parts(reg) if p["id"] in want]
    return all_parts(reg)


def into_repo(link, target):
    """True when the link's target is this repo or lies under it (compared as a path, not as text,
    so a sibling like ~/Projects/other is not Drift's). Works for dangling links."""
    path = os.path.normpath(os.path.join(link.parent, target))
    return any(path == str(r) or path.startswith(str(r) + os.sep) for r in {REPO, REPO.resolve()})


def linked_checkout(home=None):
    """The checkout `drift install` linked into $HOME (where ~/.local/bin/drift points), None when
    there is no such link or it points nowhere (a checkout that moved)."""
    link = Path(home or HOME) / ".local/bin/drift"
    if not link.is_symlink():
        return None
    repo = Path(os.path.realpath(link)).parents[1]
    return repo if (repo / "bin/drift").is_file() else None


def installs_here(repo=None, home=None):
    """Whether this checkout may link itself into $HOME: it is the one linked there already,
    or none is and it is no git worktree (a lane's worktree is removed after its merge; its parts
    come with `drift update` on the installed checkout)."""
    repo = Path(repo or REPO).resolve()
    linked = linked_checkout(home)
    if linked is not None:
        return linked.resolve() == repo
    return not (repo / ".git").is_file()


# The user's own home, whatever HOME or a test patches say: where the live desktop reads its links.
REAL_HOME = Path(pwd.getpwuid(os.getuid()).pw_dir)


def foreign_to(path):
    """True when `path` lies in the user's real home and this checkout is not the one installed
    there: a link from a clean test copy or a worktree dangles once that folder is gone, and
    the live unit or surface with it. Whatever HOME is patched to, the real home's own link decides."""
    path = Path(os.path.abspath(path))
    return path.is_relative_to(REAL_HOME) and not installs_here(home=REAL_HOME)


def refused(path):
    """Report and True when this checkout must not write `path` (foreign_to)."""
    if not foreign_to(path):
        return False
    report("WARN", f"not written: {path} is in your home, and {REPO} is not the checkout installed there "
                   f"({linked_checkout(REAL_HOME)}); `drift install` from that one")
    return True


def stale_links():
    """Install links into a checkout that moved (dangling into this repo) and links into this repo
    that no part installs any more."""
    out = []
    wanted = {home_path(h) for p in all_parts(registry()) for h in install_map(p)}
    hypr = [HYPR] + ([d for d in HYPR.rglob("*") if d.is_dir() and not d.is_symlink()] if HYPR.is_dir() else [])
    for d in (QS_HOME, UNITS, HOME / ".local/bin", USER_WIDGETS, *hypr):
        if not d.is_dir():
            continue
        for l in d.iterdir():
            if l.is_symlink():
                target = os.readlink(l)
                if not l.exists() and into_repo(l, target):
                    out.append(l)
                elif l not in wanted and l.exists() and l.resolve().is_relative_to(REPO.resolve()) and d == QS_HOME:
                    out.append(l)
    return out


def links_off(repo):
    """The links `install` would still make for an installed part (a program it gained) and the stale
    ones it would take away, as paths; [] for a checkout that is not the one installed."""
    if Path(repo).resolve() != REPO.resolve() or not installs_here(home=HOME):
        return []
    missing = [home_path(h) for p in installed_parts(registry()) for h in install_map(p)]
    return [rel(l) for l in [m for m in missing if not (m.exists() or m.is_symlink())] + stale_links()]


# MemoryTHP= came with systemd 260 (its NEWS, "CHANGES WITH 260"); 259 (Ubuntu 26.04) logs "Unknown key"
# for it at every daemon-reload. So it is a drop-in, linked only where systemd knows it.
THP_SYSTEMD = 260


def thp_units():
    """The units with a MemoryTHP= drop-in in the repo: every Quickshell unit, which lint requires."""
    return sorted(d.parent.name.removesuffix(".service.d") for d in (REPO / "systemd").glob("*.service.d/memory-thp.conf"))


def systemd_version():
    """The running systemd's version (259), 0 when unknown."""
    m = re.match(r"systemd (\d+)", run(["systemctl", "--version"])[1])
    return int(m.group(1)) if m else 0


def thp_dropin(unit):
    """(repo path, path under $HOME) of the unit's drop-in."""
    return (f"systemd/{unit}.service.d/memory-thp.conf", f".config/systemd/user/{unit}.service.d/memory-thp.conf")


def link_thp(version, unit):
    """Link the unit's MemoryTHP= drop-in with systemd 260 or newer, take Drift's link away with an older one."""
    r, h = thp_dropin(unit)
    link, target = home_path(h), REPO / r
    if refused(link):
        return
    ours = link.is_symlink() and os.readlink(link) == str(target)
    if version >= THP_SYSTEMD:
        if ours:
            return
        if link.exists() or link.is_symlink():
            report("WARN", f"{rel(link)} is in the way (not a link to {r}): {unit} keeps transparent huge pages")
            return
        link.parent.mkdir(parents=True, exist_ok=True)
        os.symlink(target, link)
        report("ok", f"linked {rel(link)} -> {r} (systemd {version} knows MemoryTHP=)")
    elif ours:
        link.unlink()
        if not any(link.parent.iterdir()):
            link.parent.rmdir()
        report("ok", f"removed {rel(link)}: systemd {version or '(unknown)'} does not know MemoryTHP= (260 or newer)")


PORTALS_TEMPLATE = "config/hyprland-portals.conf"
PORTALS_DIR = ".config/xdg-desktop-portal"


def write_portals():
    """Write the portal configuration for the Hyprland session where there is none: without
    one, the portals of other desktops compete for the file dialog and screen sharing. Any
    portals.conf or *-portals.conf there is the user's own and stays."""
    folder = home_path(PORTALS_DIR)
    if folder.is_dir() and any(folder.glob("*portals.conf")) or refused(folder):
        return
    folder.mkdir(parents=True, exist_ok=True)
    target = folder / "hyprland-portals.conf"
    shutil.copyfile(REPO / PORTALS_TEMPLATE, target)
    report("ok", f"wrote {rel(target)} (which portal answers which interface; xdg-desktop-portal reads it at its next start)")


def local_bin_on_path(path=None, home=None):
    """Whether ~/.local/bin, where `drift` and the helpers are linked, is on PATH: not on Arch by
    default, and on Ubuntu only when the folder existed at login."""
    folder = os.path.realpath(home or HOME) + "/.local/bin"
    path = os.environ.get("PATH", "") if path is None else path
    return any(os.path.realpath(os.path.expanduser(p)) == folder for p in path.split(":") if p)


def swaps_hypr(parts, stale, replace):
    """True when this install takes away or replaces something under ~/.config/hypr: a stale link,
    or (--replace) a file in the way of one of Drift's links. Between the two Hyprland's autoreload
    can find a module missing and run on its defaults. A link made where nothing was is no
    such moment."""
    if any(l.is_relative_to(HYPR) for l in stale):
        return True
    return replace and any(home_path(h).is_relative_to(HYPR) and not linked(h, r) and (home_path(h).exists() or home_path(h).is_symlink())
                           for p in parts for h, r in install_map(p).items())


def install_dry_run(parts, replace=False):
    """`drift install --dry-run`: what an install would link, move, remove and write, from
    the same checks; nothing is changed, started or stopped."""
    from . import partlua
    if LIVE and foreign_to(HOME):
        report("FAIL", f"would refuse: {REPO} is not the checkout installed in your home ({linked_checkout(REAL_HOME)})")
        return
    for l in stale_links():
        report("ok", f"would remove stale link {rel(l)} -> {os.readlink(l)}")
    for p in parts:
        for h, r in install_map(p).items():
            link = home_path(h)
            if linked(h, r) or refused(link):
                continue
            if link.exists() or link.is_symlink():
                if replace:
                    report("ok", f"would move {rel(link)} to {rel(BACKUPS)}/<now>/ and link it -> {r}")
                else:
                    report("WARN", f"{rel(link)} is in the way (not a link to {r}): an install would leave it and fail; `--replace` moves it")
                continue
            report("ok", f"would link {rel(link)} -> {r}")
    core = any(p["kind"] == "core" for p in parts)
    if core and not DRIFT_CONFIG.is_dir():
        report("ok", f"would create {rel(DRIFT_CONFIG)}")
    folder = home_path(PORTALS_DIR)
    if core and not (folder.is_dir() and any(folder.glob("*portals.conf"))) and not refused(folder):
        report("ok", f"would write {rel(folder / 'hyprland-portals.conf')}")
    target = partlua.path()
    if not target.is_file() or target.read_text() != partlua.text():
        report("ok", f"would write {rel(target)}")
    if core and missing():
        report("ok", "would run `drift apply` (its files are not there yet): `drift apply --dry-run` lists them")
    if LIVE:
        report("ok", "would run systemctl --user daemon-reload" + (" and enable drift-lid.service" if core else ""))
    report("ok", "dry run: nothing changed")


def install(parts, replace=False):
    if LIVE and foreign_to(HOME):
        report("FAIL", f"not installed: {REPO} is not the checkout installed in your home ({linked_checkout(REAL_HOME)}); "
                       "run `drift install` there, or remove ~/.local/bin/drift first to switch checkouts")
        return
    if any(p["kind"] == "core" for p in parts) and not DRIFT_SETTINGS.exists() and not linked(".local/bin/drift", "bin/drift"):
        # A new home, before anything is linked: an update runs this too, with the links there.
        WELCOME.parent.mkdir(parents=True, exist_ok=True)
        WELCOME.touch()
    stamp = time.strftime("%Y%m%d-%H%M%S")
    current_units = {f"{p['service']}.service" for p in parts if p.get("service")}
    stale = stale_links()
    held = LIVE and swaps_hypr(parts, stale, replace) and hypr.hold()
    for l in stale:
        target = os.readlink(l)
        if LIVE and l.parent == UNITS and l.name not in current_units:
            # A target only disabled: stopping it would stop what is still PartOf it until the
            # daemon-reload below (drift-standalone.target, now drift-session.target).
            run(["systemctl", "--user", "disable"] + ([] if l.name.endswith(".target") else ["--now"]) + [l.name])
        if l.is_symlink():  # `systemctl disable` removes a linked unit itself
            l.unlink()
        report("ok", f"removed stale link {rel(l)} -> {target}")
    for p in parts:
        for h, r in install_map(p).items():
            link, target = home_path(h), REPO / r
            if linked(h, r) or refused(link):
                continue
            if link.exists() or link.is_symlink():
                if not replace:
                    report("FAIL", f"{rel(link)} is in the way (not a link to {r}); `drift install --replace` moves it to {rel(BACKUPS)}/{stamp}/")
                    continue
                if link.is_dir() and not link.is_symlink():
                    # Runtime state lives next to the code: carry it over.
                    for s in STATE_FILES:
                        if (link / s).is_file() and not (target / s).exists():
                            shutil.copy2(link / s, target / s)
                backup = BACKUPS / stamp / h
                backup.parent.mkdir(parents=True, exist_ok=True)
                shutil.move(str(link), str(backup))
                report("ok", f"moved old {rel(link)} to {rel(backup)}")
            link.parent.mkdir(parents=True, exist_ok=True)
            os.symlink(target, link)
            report("ok", f"linked {rel(link)} -> {r}")
    if held:
        problem = hypr.release()
        report("FAIL" if problem else "ok", f"Hyprland: {problem}" if problem else "Hyprland's config reloaded")
    if any(p["kind"] == "core" for p in parts) and not DRIFT_CONFIG.is_dir():
        # Every part watches the settings store in it; a watch on a missing folder sees nothing.
        DRIFT_CONFIG.mkdir(parents=True)
        report("ok", f"created {rel(DRIFT_CONFIG)} (the settings store's folder)")
    if any(p["kind"] == "core" for p in parts):
        # Drop-in bar widgets (docs/WIDGETS.md).
        USER_WIDGETS.mkdir(exist_ok=True)
    if any(p["kind"] == "core" for p in parts):
        write_portals()
        # A new home: today's defaults, no part.json `pin` (settings.py).
        settle_pins()
    if LIVE and (REPO / ".git").exists():
        run(["git", "-C", str(REPO), "config", "core.hooksPath", "hooks"])
    version = systemd_version()
    for unit in thp_units():
        if any(p.get("service") == unit for p in parts):
            link_thp(version, unit)
    if LIVE:
        run(["systemctl", "--user", "daemon-reload"])
    if any(p["kind"] == "core" for p in parts):
        # drift-lid starts with a Drift session only where `drift apply` wrote lid-inhibit (its
        # condition), so it is enabled everywhere. A link left in default.target.wants/
        # from an older version (the inhibitor held in GNOME too) goes by hand: reenable's disable
        # takes the linked unit file itself away. apply starts or stops it.
        (UNITS / "default.target.wants" / "drift-lid.service").unlink(missing_ok=True)
        code, out = systemctl("enable", "drift-lid.service")
        if code != 0:
            report("FAIL", f"systemctl --user enable drift-lid.service: {out.strip()[:200]}")
    # The parts' keys and layers (part.json): a part installed or updated may bring new ones. Hyprland
    # watches only a file that was there when it loaded, so a new or changed one is a reload.
    if write_parts_lua() and LIVE and os.environ.get("HYPRLAND_INSTANCE_SIGNATURE"):
        problem = hypr.release()
        if problem:
            report("WARN", f"parts.lua written; Hyprland: {problem}")
    if any(p["kind"] == "core" for p in parts) and missing():
        # The Hyprland module and drift-idle load what it writes; until the first change, the defaults.
        # After daemon-reload: apply starts or stops drift-lid.
        apply()
    # In a terminal only: Settings → Updates runs install in a unit, whose PATH says nothing of the shell's.
    if LIVE and sys.stdin.isatty() and not local_bin_on_path():
        report("WARN", "~/.local/bin is not on PATH: `drift` is not found by name until it is (add it to your shell's PATH; on Ubuntu a new login does it); ~/.local/bin/drift works meanwhile")
    if not common.fails:
        report("ok", f"installed {len(parts)} parts from {REPO}" + (" (git hooks on, systemd reloaded)" if LIVE else ""))
        if any(p["kind"] == "core" for p in parts) and not (DRIFT_CONFIG / "colors.json").is_file():
            # A first install: the hand steps after it are one command.
            report("ok", "next: `drift setup` (packages, colours, Hyprland module, services, login session)")
