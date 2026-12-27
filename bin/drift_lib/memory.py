"""`drift mem` and doctor's memory line: what each drift-* unit holds, from its cgroup.

One number per unit, the same `systemctl --user show -p MemoryCurrent` reports, split by
memory.stat into
  heap   anonymous memory: QML objects, JavaScript, decoded images in RAM, Qt itself;
  gpu    shmem: on an integrated GPU the window buffers and textures live in shared memory
         charged to the unit (on a dedicated GPU they sit in VRAM and are not counted here);
  other  the rest: kernel memory, page cache charged to the unit.
Limits: a page shared by several processes counts in the unit that touched it first; libraries
mapped from disk are page cache, not counted twice per unit. Numbers of a young process are low:
caches fill as the surface is used, so compare units that have been up for a while (`up`).
"""
import json
import time
from pathlib import Path

from .common import report, run

CGROUP = Path("/sys/fs/cgroup")

DRM = Path("/sys/class/drm")

# Idle normal (MiB) with Intel graphics (Mesa) and three 2560 px monitors, measured after
# use (launcher, clipboard, power menu and overview opened and closed, bar popouts opened). doctor
# warns at twice that (and at least 150 MiB above it): a cache that keeps growing or a leak.
NORMAL = {
    "drift-bar": 275,  # 300 before its smaller texture atlas
    "drift-dock": 130,
    "drift-settings": 150,
    "drift-launcher": 100,
    "drift-notifications": 90,
    "drift-overview": 70,
    "drift-clipboard": 50,
    "drift-osd": 50,
    "drift-power": 50,
    "drift-switcher": 40,
    "drift-polkit": 40,
}

# With an NVIDIA card and three 2560 px monitors: the total of each unit up 30 minutes after normal
# use, rounded to 5 MiB, checked again after 3 hours without a restart
# (docs/MEMORY.md#the-normal-sizes). A unit marked "grew" was clearly larger after the hours; it keeps
# its 30-minute size, so growth still warns. Those got MemoryTHP=disable since: their numbers were
# taken with huge pages and are on the high side now.
NORMAL_NVIDIA = {
    "drift-bar": 335,  # grew
    "drift-settings": 130,  # open, every page visited three times
    "drift-dock": 145,  # grew
    "drift-notifications": 135,  # grew
    "drift-launcher": 110,  # grew
    "drift-wallpaper": 105,
    "drift-drives": 95,
    "drift-osd": 90,  # grew
    "drift-polkit": 80,
    "drift-power": 75,
    "drift-clipboard": 65,
    "drift-overview": 60,
    "drift-switcher": 60,
}

NORMALS = {"integrated": NORMAL, "nvidia": NORMAL_NVIDIA}
MESA_INTEGRATED = {"i915", "xe"}


def gpu_kind(drm=DRM):
    """'integrated' (Intel with Mesa), 'nvidia' (the proprietary driver) or 'unknown'.

    The kernel driver of each card that has a connected monitor, from /sys/class/drm: readable by
    any user, no GL context and no extra tool. A loaded `nvidia` module alone is not enough (a
    laptop with both GPUs renders on the integrated one). Other drivers (amdgpu, nouveau) or a mix
    are 'unknown'; normals() then uses the integrated set.
    """
    drivers = set()
    try:
        for out in drm.glob("card*-*"):
            if (out / "status").read_text().strip() != "connected":
                continue
            card = drm / out.name.split("-", 1)[0]
            drivers.add((card / "device" / "driver").resolve().name)
    except OSError:
        return "unknown"
    if drivers == {"nvidia"}:
        return "nvidia"
    if drivers and drivers <= MESA_INTEGRATED:
        return "integrated"
    return "unknown"


def normals(kind):
    """The normals for a GPU kind; an unknown kind uses the integrated (laptop) set."""
    if kind == "nvidia":
        return NORMAL_NVIDIA
    return NORMAL


def ceiling(unit, kind="integrated"):
    n = normals(kind).get(unit)
    return max(2 * n, n + 150) if n else None


def _cgroup(unit):
    code, out = run(["systemctl", "--user", "show", unit, "-p", "ControlGroup", "--value"])
    path = out.strip()
    return CGROUP / path.lstrip("/") if code == 0 and path else None


def _uptime(unit):
    code, out = run(["systemctl", "--user", "show", unit, "-p", "ExecMainStartTimestampMonotonic", "--value"])
    try:
        start = int(out.strip()) / 1e6
    except ValueError:
        return None
    return time.clock_gettime(time.CLOCK_MONOTONIC) - start if start else None


def cgroup_memory(cg):
    """{total, heap, gpu, other} in MiB from a cgroup folder, or None if unreadable."""
    try:
        total = int((cg / "memory.current").read_text())
        stat = dict(l.split() for l in (cg / "memory.stat").read_text().splitlines())
    except (OSError, TypeError, ValueError):
        return None
    mib = 1024 * 1024
    heap, gpu = int(stat.get("anon", 0)), int(stat.get("shmem", 0))
    return {"total": round(total / mib, 1), "heap": round(heap / mib, 1), "gpu": round(gpu / mib, 1),
            "other": round(max(total - heap - gpu, 0) / mib, 1)}


def unit_memory(unit):
    """{unit, total, heap, gpu, other, up} in MiB and seconds, or None if it is not running."""
    m = cgroup_memory(_cgroup(unit))
    return m and {"unit": unit, **m, "up": _uptime(unit)}


def drift_units():
    code, out = run(["systemctl", "--user", "list-units", "drift-*.service", "--state=active", "--plain", "--no-legend"])
    return sorted(l.split()[0].removesuffix(".service") for l in out.splitlines() if l.strip())


def measure():
    rows = [m for m in (unit_memory(u) for u in drift_units()) if m]
    return sorted(rows, key=lambda r: -r["total"])


def age(s):
    if s is None:
        return "?"
    return f"{s / 3600:.1f} h" if s >= 3600 else f"{s / 60:.0f} min"


def table(rows):
    lines = [f"{'unit':24} {'total':>7} {'heap':>7} {'gpu':>7} {'other':>7}  up"]
    for r in rows:
        lines.append(f"{r['unit']:24} {r['total']:7.0f} {r['heap']:7.0f} {r['gpu']:7.0f} {r['other']:7.0f}  {age(r['up'])}")
    lines.append(f"{'together (MiB)':24} {sum(r['total'] for r in rows):7.0f} {sum(r['heap'] for r in rows):7.0f} "
                 f"{sum(r['gpu'] for r in rows):7.0f} {sum(r['other'] for r in rows):7.0f}")
    return lines


def mem_cmd(rest, quiet=False):
    """The table (or --json); quiet: only the units far above their normal (the ones doctor warns about)."""
    rows = measure()
    if quiet:
        kind = gpu_kind()
        rows = [r for r in rows if ceiling(r["unit"], kind) and r["total"] > ceiling(r["unit"], kind)]
        if not rows and "--json" not in rest:
            return 0
    if "--json" in rest:
        print(json.dumps(rows))
    else:
        print("\n".join(table(rows)))
    return 0


def check_memory(rows=None, kind=None):
    """doctor: the total as information; a WARN only for a unit far above its normal."""
    rows = measure() if rows is None else rows
    if not rows:
        return
    kind = gpu_kind() if kind is None else kind
    norm = normals(kind)
    for r in rows:
        top = ceiling(r["unit"], kind)
        if top and r["total"] > top:
            report("WARN", f"{r['unit']} holds {r['total']:.0f} MiB (heap {r['heap']:.0f}, gpu {r['gpu']:.0f}), its normal is "
                           f"about {norm[r['unit']]}: a cache that keeps growing or a leak (`drift mem`; a restart frees it)")
    top = ", ".join(f"{r['unit'].removeprefix('drift-')} {r['total']:.0f}" for r in rows[:4])
    label = "nvidia" if kind == "nvidia" else "integrated" if kind == "integrated" else "integrated, GPU unknown"
    report("ok", f"memory: {sum(r['total'] for r in rows):.0f} MiB in {len(rows)} units ({top}, … MiB; `drift mem`; "
                 f"normals: {label})")
