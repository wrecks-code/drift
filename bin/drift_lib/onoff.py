"""`drift parts [on | off] <part …>`: which optional parts run on this machine.

Off = the part id in ~/.config/drift/off, and its service and units (part.json `units`: the
clipboard's cliphist) disabled and stopped, so it stays off after a login; doctor, reload and
the settings app read the same file. On = the line gone, the same enabled and, if they can run in
the current mode, started."""
import os

from .common import rel, report, run
from .helpers import write_atomic
from .hypr import included as hypr_included
from .paths import LIVE, OFF_FILE, UNITS
from .registry import all_parts, installed, off_ids
from .setup import unit_name

HEADER = "# Drift parts switched off on this machine (`drift parts off <id>`, or Settings). One id a line.\n"


def write_off(ids):
    OFF_FILE.parent.mkdir(parents=True, exist_ok=True)
    keep = [l for l in (OFF_FILE.read_text().splitlines() if OFF_FILE.exists() else []) if l.strip().startswith("#")] or [HEADER.strip()]
    write_atomic(OFF_FILE, "\n".join(keep + sorted(ids)) + "\n")


def systemctl(*args):
    code, out = run(["systemctl", "--user", *args], 60)
    if code:
        report("FAIL", f"systemctl --user {' '.join(args)}: {out.strip()[:200]}")
    return code == 0


def set_unit(unit, on, start):
    """Enable or disable a unit. `disable` also removes a unit file that is itself a link (how
    `drift install` puts them there): the link goes back, or the part would be half installed."""
    path = UNITS / unit
    link = os.readlink(path) if path.is_symlink() else None
    ok = systemctl("enable" if on else "disable", unit)
    if link and not path.is_symlink():
        path.symlink_to(link)
        systemctl("daemon-reload")
    if on and start:
        ok = systemctl("start", unit) and ok
    elif not on:
        ok = systemctl("stop", unit) and ok
    return ok


def used_by(reg, pid, off=()):
    """The names of the parts that are on and list `pid` in part.json `uses`."""
    return [p["name"] for p in all_parts(reg) if pid in p.get("uses", []) and p["id"] not in off]


def part_units(p):
    """The units a part's switch enables and starts, or stops and disables: its service, then its
    `units` (the clipboard's cliphist: off records nothing)."""
    return ([f"{p['service']}.service"] if p.get("service") else []) + [unit_name(u) for u in p.get("units", [])]


def switch(reg, want_on, ids):
    parts = {p["id"]: p for p in all_parts(reg)}
    bad = [i for i in ids if i not in parts or not parts[i].get("optional")]
    if not ids or bad:
        optional = ", ".join(p["id"] for p in all_parts(reg) if p.get("optional"))
        users = [f"{i} is used by {', '.join(used_by(reg, i))}" for i in bad if i in parts and used_by(reg, i)]
        report("FAIL", (f"can't switch {', '.join(bad)}" + (f" ({'; '.join(users)})" if users else "") + ": " if bad else "which part? ")
               + f"parts that can be switched off: {optional}")
        return 2
    off = set(off_ids())
    if not want_on:
        for i in ids:
            users = used_by(reg, i, off | set(ids))
            if users:
                report("WARN", f"{i} is used by {', '.join(users)}: they stay on and find its settings and files as it left them")
    off = off - set(ids) if want_on else off | set(ids)
    write_off(off)
    for i in ids:
        p = parts[i]
        word = "on" if want_on else "off"
        units = part_units(p)
        if units and installed(p) and LIVE:
            if all([set_unit(u, want_on, True) for u in units]):
                report("ok", f"{i}: {word} ({', '.join(u.removesuffix('.service') for u in units)} {'enabled and started' if want_on else 'stopped and disabled'})")
        else:
            report("ok", f"{i}: {word}" + ("" if installed(p) else " (not installed here)"))
    # Drift's Hyprland module reads the list when the config loads.
    if LIVE and any(parts[i].get("shortcuts") for i in ids) and hypr_included():
        code, out = run(["hyprctl", "reload", "config-only"])
        if code:
            report("WARN", f"`hyprctl reload` failed, the keys change at the next one: {out.strip()[:200]}")
    report("ok", f"switched-off list: {rel(OFF_FILE)}: " + (", ".join(sorted(off)) or "empty"))
    return 0
