"""`drift reload`: make running surfaces pick up changed files."""
from . import paths
from .common import report, run
from .registry import active_parts, runs_qs, unit_text


def started_at(unit):
    """Epoch of the unit's main process start, 0 when systemd does not say."""
    out = run(["systemctl", "--user", "show", unit, "-p", "ExecMainStartTimestamp", "--timestamp=unix", "--value"])[1].strip()
    try:
        return float(out.lstrip("@")) if out.startswith("@") else 0.0
    except ValueError:
        return 0.0


def new_qmldirs(qs, since):
    """The qmldir files a surface loads (kit/, parts/, surfaces/<qs>/) changed after `since`. A
    running engine keeps the types it registered: a type a qmldir lists anew stays "not a type"
    through every IPC reload, only a new process sees it (DriftEmpty after)."""
    if not since:
        return []
    found = []
    for root in (paths.KIT, paths.PARTS, paths.SURFACES / qs):
        for f in sorted(root.rglob("qmldir")) if root.is_dir() else []:
            try:
                if f.stat().st_mtime > since:
                    found.append(f)
            except OSError:
                continue
    return found


def call_reload(qs, timeout=15):
    """(code, output) of the surface's reload IPC: target "drift" (kit/qs SurfaceShell); a
    surface still running from before that answers under its own name. `qs ipc call` exits 0 with
    "Target not found." or "Function not found.": that counts as no answer."""
    for target in ("drift", qs):
        code, out = run(["qs", "-c", qs, "ipc", "call", target, "reload"], timeout)
        if code == 0 and "not found" not in out:
            return 0, out
    return code or 1, out


def reload_parts(reg, ids):
    parts = [p for p in active_parts(reg) if not ids or p["id"] in ids or p.get("store") in ids]
    for p in [p for p in parts if p.get("qs")]:
        if not p.get("service"):
            # The login screen runs under greetd's cage from its own copy: nothing to reload here.
            report("ok", f"{p['qs']}: no service of its own here (it reads its files when it next starts)")
            continue
        if p.get("onDemand") and run(["systemctl", "--user", "is-active", p["service"]])[1].strip() != "active":
            report("ok", f"{p['qs']}: not open now (it reads its files when it next starts)")
            continue
        if not runs_qs(unit_text(p["service"])):
            report("ok", f"{p['qs']}: starts per use (it reads its files when it next starts)")
            continue
        changed = new_qmldirs(p["qs"], started_at(p["service"]))
        if changed:
            names = ", ".join(str(f.relative_to(paths.REPO)) for f in changed[:3]) + (f" and {len(changed) - 3} more" if len(changed) > 3 else "")
            code = run(["systemctl", "--user", "restart", p["service"]], 60)[0]
            report("ok" if code == 0 else "WARN", f"{p['qs']}: " + (f"restarted ({names} changed since it started: new types need a new process)"
                                                                    if code == 0 else f"restart of {p['service']} failed; new types in {names} load only after one"))
            continue
        code, out = call_reload(p["qs"])
        report("ok" if code == 0 else "WARN", f"{p['qs']}: " + ("reloaded" if code == 0 else f"no reload IPC answered ({out.strip()[:120]}); save one of its files or restart {p['service']}"))
