"""`drift update`: bring this checkout to the newest Drift and run what the change needs.

`--check` fetches and says what is new: on a branch, the commits on its upstream; pinned to a
release tag, the newest tag. Without `--check` it moves there (`merge --ff-only`
or a checkout of the tag) and runs the steps the diff calls for, decided from the changed files,
never from prose (`derive`): deps, install, migrate, apply, theme, restarting every running
surface that loads a changed file, every running service whose program or data file changed and
the surface that runs a changed helper program (`restarts`),
and `drift doctor -q` last. What it will run as root (`root`: the package manager, for programs the
new version needs) is listed and asked for once before anything moves (`may_run`); a package that
was not listed is never installed (`run_deps`). A dirty or diverged checkout is refused with
the reason. On the machine that tests main it also waits for a passing full run of the
new code (`untested`): it goes only as far as the newest commit on the way that passed (`tested_on_the_way`,
main moved after `drift test --fresh`), `--test` runs the full test of the new code first (in a
clean copy, as `drift test --fresh` does), `--untested` updates anyway. The update goes to the commit
it looked at (`commit`), never further, though the branch moves on meanwhile. A move that changes hypr/ holds
Hyprland's autoreload and reloads its config once after (`move_checkout`). `--json` prints one object for `--check` and one line per step event otherwise (the
settings page reads them); `--no-fetch` compares with what the last fetch brought. What is new
comes from git alone (`whats_new`): the merged pull requests' titles and the fast-lane commits.

The way back: pending.json keeps the commit the update came from. A unit the restart step
restarted that does not keep running (`health`) takes the checkout back there on its own
(`go_back`); after any other failed step `drift update --back` does it on request. The commit
that failed so is remembered (failed.json): an update to it again is refused until origin moved
past it or `--force` is given.

One update at a time: `update_lock` around the update, `--back`, `--test` and
`drift show`. A second caller says who runs and ends with 1.
"""
import ast
import fcntl
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import time
from contextlib import contextmanager
from pathlib import Path

from . import deps, hypr
from .common import git_env, load_json
from .reload import call_reload
from .helpers import write_atomic
from .install import links_off
from .paths import DRIFT_SETTINGS, DRIFT_STATE, REPO

# Release tags: the old `vMAJOR.MINOR.PATCH` (up to v0.5.0) and calendar versions
# `vYYYY.MM.DD` (the first release of a day) and `vYYYY.MM.DD.N` (the Nth, from 2). One order for
# both: a calendar tag's year makes it newer than every v0.x.
TAG = re.compile(r"^v(\d+)\.(\d+)\.(\d+)(?:\.(\d+))?$")
CALENDAR = re.compile(r"^v(\d{4})\.(\d\d)\.(\d\d)(?:\.([2-9]|[1-9]\d+))?$")
# What a surface starts with Quickshell's `Process` (pw-dump, nmcli monitor, the agents) descends from
# its main `qs` and is its own: a restart ends it and the new `qs` starts it again. What it starts with
# `execDetached` is reparented to the user's systemd and may be the user's (a program started from the
# bar); of those only these, and what a part lists under `helpers` in its part.json, are its own
# (docs/GOTCHAS.md).
CGROUP_OK = {"qs", "hyprctl", "mkdir"}
# Holds something the user switched on (Keep awake): a restart drops it, though the surface started it.
HOLDS = {"systemd-inhibit"}
CGROUP_ROOT = Path("/sys/fs/cgroup")
PROC = Path("/proc")
# The steps an update still owes: a failed or interrupted one is run again by the next `drift update`
# (the checkout is already at the new version then, so the diff would show nothing). `from` is the
# commit it came from: `drift update --back` returns there.
PENDING = DRIFT_STATE / "updates/pending.json"
# The last update that moved the checkout, {repo, from, to}: `drift update --back` after a finished one.
MOVED = DRIFT_STATE / "updates/moved.json"
# How long a restarted unit must keep running (same main PID, a surface answering its IPC) to count
# as up. Quickshell exits within a second on a config that does not load (exit 255, 0.3.2).
# DRIFT_SETTLE_S: shorter in the tests, whose stand-in systemctl answers at once.
SETTLE_S = float(os.environ.get("DRIFT_SETTLE_S") or 3)
# The longest a `systemctl --user restart` may take before the update counts it as failed.
RESTART_S = 30
# The longest the deps step (the package manager, a password asked first) may take; then it is
# ended with everything it started (`run_in_group`). DRIFT_DEPS_TIMEOUT_S: shorter in the tests.
DEPS_TIMEOUT_S = float(os.environ.get("DRIFT_DEPS_TIMEOUT_S") or 600)
# One update at a time. Two at once (Settings → Updates and a terminal) ran their restarts together: one's restart was the other's failed health check ("a
# new main PID") and took a good update back, and both wrote pending.json.
LOCK = DRIFT_STATE / "updates/lock"
# The commit whose restarted parts did not come up, which the update went back from: {commit, at, why}.
FAILED = DRIFT_STATE / "updates/failed.json"
_held = None  # the lock file while this process holds the lock


class Busy(Exception):
    """Another process holds the update lock: str() says who, as the lock file has it."""


@contextmanager
def update_lock(what, path=None):
    """Hold the update lock while the block runs, or raise Busy at once. Re-entrant in one process
    (`drift update --test` runs the full test, which takes it too). flock: it ends with the process,
    so a killed update leaves no stale lock. The file says who holds it ("<pid> <since> <what>")."""
    global _held
    if _held is not None:
        yield
        return
    path = path or LOCK
    path.parent.mkdir(parents=True, exist_ok=True)
    f = open(path, "a+")
    try:
        fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        f.seek(0)
        holder = f.read().strip()
        f.close()
        raise Busy(holder) from None
    f.seek(0)
    f.truncate()
    f.write(f"{os.getpid()} {int(time.time())} {what}\n")
    f.flush()
    _held = f
    try:
        yield
    finally:
        _held = None
        f.seek(0)
        f.truncate()
        fcntl.flock(f, fcntl.LOCK_UN)
        f.close()


def busy_text(holder):
    """"an update is running (`drift update`, pid 123, since 18:40): …" from the lock file's line;
    "a full test is running …" while `drift test --fresh` or the daily run holds it."""
    pid, _, rest = str(holder).partition(" ")
    since, _, what = rest.partition(" ")
    who = ", ".join(x for x in (f"`{what}`" if what else "", f"pid {pid}" if pid.isdigit() else "",
                                f"since {time.strftime('%H:%M', time.localtime(int(since)))}" if since.isdigit() else "") if x)
    kind = "a full test" if what.startswith("drift test") else "an update"
    return f"{kind} is running ({who or 'another process'}): wait until it ends"


def failed_data():
    try:
        data = json.loads(FAILED.read_text())
    except (OSError, ValueError):
        return {}
    return data if isinstance(data, dict) and data.get("commit") else {}


def remember_failed(commit, why):
    write_atomic(FAILED, json.dumps({"commit": commit, "at": int(time.time()), "why": why}))


def failed_text(repo, data):
    when = time.strftime("%Y-%m-%d %H:%M", time.localtime(data.get("at", 0)))
    return (f"{describe(repo, data['commit'], dirty=False)} failed here at {when} ({data.get('why') or 'a part did not come up'}) "
            "and the update went back: `drift update` waits for a newer commit (`--force` tries this one again)")


def pending_data(repo, path=None):
    """pending.json (or `path`: MOVED) when it is about the version `repo` is at, else {}."""
    try:
        data = json.loads((path or PENDING).read_text())
    except (OSError, ValueError):
        return {}
    head = out(repo, "rev-parse", "HEAD")
    return data if isinstance(data, dict) and data.get("repo") == str(repo) and data.get("to") == head and head else {}


def load_pending(repo):
    """The steps still owed for the version `repo` is at, or []."""
    return pending_data(repo).get("steps", [])


def save_pending(repo, to, steps, frm=""):
    if not steps:
        PENDING.unlink(missing_ok=True)
        return
    write_atomic(PENDING, json.dumps({"repo": str(repo), "from": frm, "to": to, "steps": steps}))


def git(repo, *args, timeout=30):
    """(code, stdout, stderr) of a git command in `repo`. It never asks for a user name or password, in
    the terminal or (GIT_ASKPASS) in a window: a public origin needs none, and nobody may be there."""
    try:
        r = subprocess.run(["git", "-C", str(repo), *args], capture_output=True, text=True, timeout=timeout,
                           env=git_env(GIT_TERMINAL_PROMPT="0", GIT_ASKPASS="", LC_ALL="C"))
        return r.returncode, r.stdout.rstrip(), r.stderr.strip()
    except (OSError, subprocess.TimeoutExpired) as e:
        return 99, "", str(e)


def out(repo, *args):
    code, o, _ = git(repo, *args)
    return o if code == 0 else ""


def tag_key(tag):
    m = TAG.match(tag or "")
    return (*(int(x) for x in m.groups()[:3]), int(m.group(4) or 1)) if m else None


def is_calendar(tag):
    return bool(CALENDAR.match(tag or ""))


def calendar_tags(repo, ref):
    """The calendar release tags `ref` contains, oldest first."""
    return sorted((t for t in out(repo, "tag", "-l", "v*", "--merged", ref).splitlines() if is_calendar(t)), key=tag_key)


def newest_tag(tags):
    tags = [t for t in tags if tag_key(t)]
    return max(tags, key=tag_key) if tags else None


PR_MERGE = re.compile(r"^Merge pull request #(\d+) from ")
AFTER_MERGE = re.compile(r"^After the merge:\s*(\S.*)$", re.I)
LOG_FORMAT = "%P%x1f%s%x1f%b%x1e"


def whats_new(log):
    """What `git log --first-parent --format=LOG_FORMAT old..new` brought, newest first:
    (entries, manual). An entry is a merged pull request's title (the merge commit body's first
    line) with its number, unless the title names one already (its issue's), or a fast-lane
    commit's subject. Other merges (a branch merged by hand) are left out, and so, through
    --first-parent, are the commits inside a pull request. `manual`: the "After the merge: <step>"
    lines of those commits' bodies, the steps the user does by hand."""
    entries, manual = [], []
    for rec in log.split("\x1e"):
        # `out` strips the end, and Python counts \x1e and \x1f as white space: a last body may be gone.
        fields = rec.lstrip("\n").split("\x1f")
        if len(fields) < 2:
            continue
        parents, subject, body = (fields + [""])[:3]
        lines = [l.strip() for l in body.splitlines() if l.strip()]
        if len(parents.split()) > 1:
            m = PR_MERGE.match(subject)
            if not m:
                continue
            ref = f"#{m.group(1)}"
            title = next((l for l in lines if not AFTER_MERGE.match(l)), subject)
            entry = title if re.search(r"#\d+\b", title) else f"{title} ({ref})"
        else:
            entry, ref = subject, ""
        entries.append(entry)
        manual += [m.group(1) + (f" ({ref})" if ref else "") for m in map(AFTER_MERGE.match, lines) if m]
    return entries, manual


def name_status(text):
    """`git diff --name-status` -> [(status letter, path)]; a rename is a delete and an add."""
    changes = []
    for line in text.splitlines():
        f = line.split("\t")
        if len(f) < 2:
            continue
        s = f[0][:1]
        if s in "RC" and len(f) == 3:
            if s == "R":
                changes.append(("D", f[1]))
            changes.append(("A", f[2]))
        else:
            changes.append((s, f[1]))
    return changes


def parts_at(repo, ref):
    """{part id: part.json + "apply": has apply.py} as `ref` has them."""
    files = out(repo, "ls-tree", "-r", "--name-only", ref, "parts").splitlines()
    parts = {}
    for f in files:
        p = f.split("/")
        if len(p) == 3 and p[2] == "part.json":
            try:
                parts[p[1]] = json.loads(out(repo, "show", f"{ref}:{f}") or "{}")
            except ValueError:
                parts[p[1]] = {}
    for f in files:
        p = f.split("/")
        if len(p) == 3 and p[2] == "apply.py" and p[1] in parts:
            parts[p[1]]["apply"] = True
    return parts


PART_REF = re.compile(r"parts/([A-Za-z0-9_]+)")
# The files a running surface loads; a change to any other file (a .json read at run time, a .lua
# for Hyprland) is no reason to restart one.
CODE = (".qml", ".js", ".mjs", "/qmldir")


def loads_at(repo, ref):
    """{loader: {part ids}}: the parts whose files the files of a loader name, as `ref` has them. A
    loader is "kit", "surfaces/<x>" or "parts/<id>". From the text, so a comment counts too: one
    restart too many is cheap."""
    code, text, _ = git(repo, "grep", "-I", "--null", "-o", "-E", PART_REF.pattern, ref, "--", "kit", "parts", "surfaces")
    loads = {}
    for line in text.splitlines() if code == 0 else []:
        name, _, match = line.partition("\0")
        p = name.split(":", 1)[-1].split("/")
        loader = "kit" if p[0] == "kit" else "/".join(p[:2])
        loads.setdefault(loader, set()).add(match[len("parts/"):])
    return loads


def surfaces_loading(path, parts, loads):
    """The surface services that load `path` (kit/, surfaces/<x>/ or parts/<id>/), as the new
    version has them: kit/ every surface; surfaces/<x>/ that one; parts/<id>/ its own surface,
    its host, the bar for a widget, the settings app (every part's page is there) and each surface
    whose files name parts/<id> (through kit: all of them; through another part: the surfaces that
    load that one). A part none of this places may be loaded by any surface: all of them."""
    surfaces = {q["qs"]: q["service"] for q in parts.values() if q.get("qs") and q.get("service")}
    every = set(surfaces.values())
    p = path.split("/")
    if p[0] == "kit" and len(p) > 1:
        return every
    if p[0] == "surfaces" and len(p) > 2:
        return {surfaces[p[1]]} if p[1] in surfaces else set()
    if p[0] != "parts" or len(p) < 3:
        return set()

    def of_part(pid, seen):
        if pid in seen:
            return set()
        seen.add(pid)
        part = parts.get(pid)
        if part is None:  # removed in this version: who loaded it is gone with it
            return set(every)
        units = {part["service"]} if part.get("qs") and part.get("service") else set()
        host = parts.get(part.get("host", ""), {})
        if host.get("qs") and host.get("service"):
            units.add(host["service"])
        if part.get("kind") == "widget" and "bar" in surfaces:
            units.add(surfaces["bar"])
        for loader, ids in loads.items():
            if pid in ids:
                q = loader.split("/")
                if q[0] == "kit":
                    units |= every
                elif q[0] == "surfaces" and q[1] in surfaces:
                    units.add(surfaces[q[1]])
                elif q[0] == "parts" and q[1] != pid:
                    units |= of_part(q[1], seen)
        return units

    units = of_part(p[1], set()) or set(every)
    if "settings" in surfaces:
        units.add(surfaces["settings"])
    return units


# A unit runs a program of this repo when its ExecStart is `%h/.local/bin/<name>` (what `install`
# links bin/<name> to); one with a program from the distro (qs, hypridle, udiskie) is not ours to restart.
EXEC_BIN = re.compile(r"^ExecStart=[-@:+!]*%h/\.local/bin/([^\s/]+)", re.M)
# What Hyprland runs once at its start (drift-session, drift-autostart): no unit holds it, a new
# login runs the new version.
LOGIN = "hypr/drift/autostart.lua"
LOCAL_BIN = re.compile(r"\.local/bin/([A-Za-z0-9_-]+)")
PYTHON = re.compile(r"#!.*python")
# A data file a program reads once at its start and names in its own text (night light's
# parts/nightLight/defaults.js): when it changes, the program restarts. Only the file under bin/
# itself is read for it, not the drift_lib modules (lint.py names parts/dock/defaults.js as an example).
DATA_FILE = re.compile(r"parts/[A-Za-z0-9_]+/[A-Za-z0-9_-]+\.(?:js|json)\b")


def lib_imports(text, in_lib):
    """The drift_lib modules a Python file imports, anywhere in it (a function-level import runs
    once and stays loaded too): {module name}, "__init__" for the package itself."""
    try:
        tree = ast.parse(text)
    except (SyntaxError, ValueError):
        return set()
    mods = set()
    for n in ast.walk(tree):
        if isinstance(n, ast.Import):
            for a in n.names:
                if a.name == "drift_lib" or a.name.startswith("drift_lib."):
                    mods |= {"__init__", *a.name.split(".")[1:2]}
        elif isinstance(n, ast.ImportFrom):
            if n.level == 0 and n.module and (n.module == "drift_lib" or n.module.startswith("drift_lib.")):
                base = n.module[len("drift_lib"):].lstrip(".")
            elif n.level == 1 and in_lib:
                base = n.module or ""
            else:
                continue
            mods.add("__init__")
            mods |= {base.split(".")[0]} if base else {a.name for a in n.names}
    return mods


def program_files(repo, ref, path):
    """`path`, for a Python program every drift_lib module it imports (through each other), and the
    data files under parts/ that the program's own text names (and `ref` has)."""
    files, todo = set(), [path]
    while todo:
        f = todo.pop()
        if f in files:
            continue
        files.add(f)
        text = out(repo, "show", f"{ref}:{f}")
        if f == path:
            files |= {d for d in dict.fromkeys(DATA_FILE.findall(text)) if out(repo, "ls-tree", "--name-only", ref, d)}
        if f.endswith(".py") or PYTHON.match(text):
            todo += [f"bin/drift_lib/{m}.py" for m in lib_imports(text, f.startswith("bin/drift_lib/"))]
    return files


def program_path(repo, ref, name):
    """Where `ref` keeps the program `install` links to ~/.local/bin/<name>: a shared one in bin/,
    else the part's own (parts/<id>/<name>); bin/<name> when `ref` has neither."""
    if out(repo, "ls-tree", "--name-only", ref, f"bin/{name}"):
        return f"bin/{name}"
    own = [p for p in out(repo, "ls-tree", "-r", "--name-only", ref, "parts/").splitlines()
           if re.fullmatch(rf"parts/[^/]+/{re.escape(name)}", p)]
    return own[0] if own else f"bin/{name}"


def programs_at(repo, ref):
    """({unit: files}, {login program: files}) as `ref` has them: the user units whose ExecStart
    runs a program of this repo (systemd/*.service) and the programs LOGIN runs."""
    units, login = {}, {}
    for f in out(repo, "ls-tree", "--name-only", ref, "systemd/").splitlines():
        # A template (drift-failed@) runs only for a moment, per instance: nothing to restart.
        if f.endswith(".service") and "@" not in f and (m := EXEC_BIN.search(out(repo, "show", f"{ref}:{f}"))):
            units[Path(f).stem] = program_files(repo, ref, program_path(repo, ref, m.group(1)))
    for name in dict.fromkeys(LOCAL_BIN.findall(out(repo, "show", f"{ref}:{LOGIN}"))):
        login[name] = program_files(repo, ref, program_path(repo, ref, name))
    return units, login


def programs_for(changes, repo, ref):
    """programs_at, asked only when a change can be one of those programs or what they read."""
    return programs_at(repo, ref) if any(p.startswith(("bin/", "parts/")) for _, p in changes) else ({}, {})


def helpers_by_unit(parts):
    """{surface service: [(part id, helper)]}: the programs part.json `helpers` names, under the
    unit they run in. A surface's own run in its unit; a part hosted by a surface (`host`: the
    calendar page's drift-calendar, which the bar's widgets start) in its host's."""
    out = {}
    for pid, q in parts.items():
        unit = q.get("service") if q.get("qs") else (parts.get(q.get("host"), {}).get("service") if q.get("host") else None)
        if unit:
            out.setdefault(unit, []).extend((pid, h) for h in q.get("helpers", []))
    return out


def kept_at(repo, ref, parts):
    """{surface service: {helper: files}} as `ref` has them: the programs of this repo that a part
    names in its part.json `helpers` (its own, another part's, or a shared one of bin/) and so
    may keep running as a surface's child (the bar starts drift-nm-agent and drift-bt-agent and
    holds them). Whether one runs now is for run_restart to see in the unit's cgroup:
    drift-calendar is named there too, and runs only for a moment."""
    kept = {}
    for unit, hs in helpers_by_unit(parts).items():
        for pid, h in hs:
            # Its own part's folder first, then bin/ or another part's (the bar starts wifi's drift-nm-agent).
            own = f"parts/{pid}/{h}"
            path = own if out(repo, "ls-tree", "--name-only", ref, own) else program_path(repo, ref, h)
            if out(repo, "ls-tree", "--name-only", ref, path):
                kept.setdefault(unit, {})[h] = program_files(repo, ref, path)
    return kept


def restarts(changes, parts, loads, programs=None):
    """{unit: [paths]}: what the running units must restart for. Surfaces: Quickshell's reload is
    not enough: right after a checkout has written the files it can still show an old popout. So
    every running surface that loads an added, changed or removed file restarts. Services
    (`programs`, from programs_at): a program reads its file once at its start (bash keeps the
    text it parsed, Python its imported modules) and would go on
    with the old text. So every unit whose program or one of its modules changed restarts."""
    units = {}
    for s, p in changes:
        if p.endswith(CODE):
            for u in surfaces_loading(p, parts, loads):
                units.setdefault(u, []).append(p)
        for u, files in (programs or {}).items():
            if p in files:
                units.setdefault(u, []).append(p)
    return units


SESSION_FILES = ("session/hyprland-drift.desktop", "session/start-hyprland-drift")


def session_here():
    """The session files installed on this machine (doctor.session_files: found where the login
    screen and the login PATH look)."""
    from .doctor import session_files
    return tuple(r for r, p in session_files().items() if p)


def derive(changes, parts, loads=None, programs=None, login=None, kept=None, session=None):
    """The steps a change needs, in the order they run: [{id, why, …}]. `changes` from
    name_status, `parts`, `loads`, `programs`, `login` and `kept` as the new version has them
    (parts_at, loads_at, programs_at, kept_at). `session`: the session files installed here
    (session_here), None for all of them."""
    steps = []

    def why(test):
        hits = [p for s, p in changes if test(s, p)]
        return short(hits)

    def add(id, test, **extra):
        w = why(test)
        if w:
            steps.append({"id": id, "why": w, **extra})

    add("deps", lambda s, p: p == "deps.json")
    add("install", lambda s, p: re.fullmatch(r"parts/[^/]+/part\.json", p) or p.startswith("systemd/")
        or (s in "AD" and (p.startswith(("hypr/", "config/")) or re.fullmatch(r"bin/[^/]+", p))))
    # Any part.json: a part's `migrations` live there. Once too often is harmless (a second run changes
    # nothing), a missed one leaves old keys in the store while the part runs on its defaults.
    # Before `restart`, so no surface reads a store with old keys.
    add("migrate", lambda s, p: p == "bin/drift_lib/migrate.py"
        or (s != "D" and re.fullmatch(r"parts/[^/]+/part\.json", p)))
    applies = {i for i, q in parts.items() if q.get("apply")}
    add("apply", lambda s, p: p == "bin/drift_lib/apply.py" or p.startswith("config/")
        or re.fullmatch(r"parts/[^/]+/apply\.py", p)
        or any(p == f"parts/{i}/defaults.js" for i in applies))
    add("theme", lambda s, p: p.startswith("theming/"))
    # A part new to this machine with a service of its own: linked by install, but nothing enables or
    # starts its unit, and Hyprland's binds for it (`drift.on`) wait for a reload.
    new = [m.group(1) for s, p in changes if s == "A" and (m := re.fullmatch(r"parts/([^/]+)/part\.json", p))]
    fresh = [i for i in new if parts.get(i, {}).get("service") and not parts[i].get("onDemand")]
    pairs = [(i, parts[i]["service"]) for i in fresh]
    # A unit new to a part this machine has (part.json `units`, its file added): linked by install,
    # but nothing enables it either (drift-playerctld, drift-xembedsniproxy).
    added = {m.group(1) for s, p in changes if s == "A" and (m := re.fullmatch(r"systemd/([^/]+)\.service", p))}
    pairs += [(i, u) for i, q in sorted(parts.items()) if i not in new for u in q.get("units", []) if u in added]
    if pairs:
        steps.append({"id": "enable", "why": ", ".join(dict.fromkeys(i for i, _ in pairs)), "parts": [i for i, _ in pairs],
                      "units": [u for _, u in pairs]})
    units = restarts(changes, parts, loads or {}, programs)
    changed = {p for _, p in changes}
    # A surface's helper program that changed: the surface restarts, if the helper runs in it.
    helpers = {}
    for u, hs in (kept or {}).items():
        hit = {h: sorted(files & changed) for h, files in hs.items() if files & changed}
        if hit:
            if u not in units:  # no code of its own changed: only a running helper is a reason
                helpers[u] = sorted(hit)
            units.setdefault(u, [])
            units[u] += [p for ps in hit.values() for p in ps if p not in units[u]]
    at_login = sorted(name for name, files in (login or {}).items() if files & changed)
    if units or at_login:
        paths = list(dict.fromkeys([p for ps in units.values() for p in ps]
                                   + sorted(p for name in at_login for p in login[name] & changed)))
        steps.append({"id": "restart", "why": short(paths), "units": sorted(units),
                      "programs": sorted(u for u in units if u in (programs or {})), "login": at_login,
                      "helpers": {u: h for u, h in sorted(helpers.items()) if u not in (programs or {})}})
    # The "Hyprland (Drift)" files are optional: only a copy installed here is out of date.
    # session/drift-greeter goes with the greeter's copy, which doctor and setup compare.
    add("session", lambda s, p: p in (SESSION_FILES if session is None else session))
    steps.append({"id": "doctor", "why": "always"})
    return steps


def with_links(steps, repo):
    """`steps` with an install step when the installed parts' links are not what the checkout ships
    although no changed file asks for one: a `git pull` by hand moved it past the change."""
    if any(s["id"] == "install" for s in steps):
        return steps
    off = links_off(repo)
    if not off:
        return steps
    steps = steps or [{"id": "doctor", "why": "always"}]
    at = next((n for n, s in enumerate(steps) if s["id"] != "deps"), len(steps))
    return steps[:at] + [{"id": "install", "why": short(off)}] + steps[at:]


def short(paths):
    return ", ".join(paths[:3]) + (f" and {len(paths) - 3} more" if len(paths) > 3 else "") if paths else ""


STEP_TITLES = {
    "fetch": "Look for updates",
    "test": "Test the new version",
    "pull": "Get the new version",
    "deps": "Install programs that became needed",
    "install": "Link new and changed parts",
    "migrate": "Carry settings over",
    "apply": "Write the files other programs read",
    "theme": "Write the colours",
    "enable": "Start the new parts",
    # Only a step an older version left owed (pending.json) is still a reload.
    "reload": "Reload the running parts",
    "restart": "Restart what runs changed files",
    "session": "Login session files",
    "health": "Check the restarted parts run",
    "back": "Go back to the version before",
    "doctor": "Health check",
    "manual": "Do by hand",
}


def release_of(repo, rev="HEAD"):
    """(tag, since): the newest release tag `rev` contains and how many changes came after it (merged
    pull requests and fast-lane commits, as What's new counts them; the raw commits when none is
    one). ("", 0) without a release tag behind it. A backup tag or any other local tag never counts."""
    tags = [t for t in out(repo, "tag", "-l", "v*", "--merged", rev).splitlines() if tag_key(t)]
    if not tags:
        return "", 0
    tag = max(tags, key=tag_key)
    entries, _ = whats_new(out(repo, "log", "--first-parent", f"--format={LOG_FORMAT}", f"{tag}..{rev}"))
    since = len(entries) or int(out(repo, "rev-list", "--count", f"{tag}..{rev}") or 0)
    return tag, since


def version_name(tag):
    """What the user reads: the tag without its v, "2026.12.14.3"."""
    return tag[1:] if tag.startswith("v") else tag


def describe(repo, rev="HEAD", dirty=True, since=True):
    """The version in words: the release tag, "2026.12.14.3", and the changes after it,
    "2026.12.14.3 (+4)" (since=False leaves them out: Settings shows them muted, apart). Without a
    release tag behind the commit "commit 1a2b3c4 of 2026-01-31 09:30". Local changes say so."""
    tag, n = release_of(repo, rev)
    if tag:
        text = version_name(tag) + (f" (+{n})" if n and since else "")
    else:
        text = out(repo, "log", "-1", "--format=commit %h of %cd", "--date=format:%Y-%m-%d %H:%M", rev) or rev
    if dirty and out(repo, "status", "--porcelain", "--untracked-files=no"):
        text += ", with local changes"
    return text


def untested(repo, target):
    """True when the full `drift test` has not passed on `target`'s code on this machine, and this
    machine tests main: it keeps a daily-run record (the daily timer or `drift test --fresh` ran here).
    False elsewhere: an install that never tests main updates as before."""
    from . import testing  # the runner's imports are only needed here
    if not testing.DAILY.exists():
        return False
    tree = out(repo, "rev-parse", f"{target}^{{tree}}")
    return bool(tree) and not passed_here(tree, testing.daily_state())


def passed_here(tree, state):
    from . import testing
    return testing.passed_before(tree, clean=True) or (state.get("tree") == tree and bool(state.get("passed")))


def tested_on_the_way(repo, commit, limit=200, only=None):
    """The newest commit on `commit`'s first-parent line after HEAD (what main was at each merge)
    whose code passed the full `drift test` here, that HEAD can fast-forward to; "" when none. Main
    moves on while `drift test --fresh` runs: the update then goes as far as what was tested.
    `only`: the commits allowed (following releases: the tagged ones)."""
    from . import testing
    state = testing.daily_state()
    for line in out(repo, "log", "--first-parent", f"-n{limit}", "--format=%H %T", f"HEAD..{commit}").splitlines()[1:]:
        sha, tree = line.split()
        if only is not None and sha not in only:
            continue
        if passed_here(tree, state) and git(repo, "merge-base", "--is-ancestor", "HEAD", sha)[0] == 0:
            return sha
    return ""


def test_failed(repo, commit):
    """The suites the last full run of `commit`'s code here failed (the daily run, `drift test
    --fresh` or `drift update --test`), [] when it passed or ran on other code."""
    from . import testing
    state = testing.daily_state()
    if state.get("passed", True) or state.get("tree") != out(repo, "rev-parse", f"{commit}^{{tree}}"):
        return []
    return state.get("failed") or ["see the log"]


def edited_files(repo):
    """Every tracked file with a local edit (staged or not), as `git status` names it."""
    return [l[3:] for l in out(repo, "status", "--porcelain", "--untracked-files=no").splitlines()]


def edited_text(files):
    return (f"Local changes in {len(files)} file(s): {', '.join(files)}. Commit them, or `drift update --stash` "
            "keeps them aside during the update and puts them back after")


STASH_NOTE = "drift update --stash"


def stash_push(repo):
    """The local edits put aside: "" when done, else what git said."""
    code, _, err = git(repo, "stash", "push", "--message", f"{STASH_NOTE} {time.strftime('%Y-%m-%d %H:%M')}")
    return "" if code == 0 else (tail(err) or "git stash failed")


def stash_pop(repo):
    """The edits back on the new version: (ok, text). A conflict undoes the half-applied pop (no
    conflict markers left in the running checkout) and keeps the stash, named, for a hand merge."""
    code, _, err = git(repo, "stash", "pop", "--index")
    if code != 0:
        code, _, err = git(repo, "stash", "pop")
    if code == 0:
        return True, "your local edits are back"
    git(repo, "reset", "--merge")
    ref = out(repo, "stash", "list", "--format=%gd %gs").splitlines()
    kept = next((l.split(" ", 1)[0] for l in ref if STASH_NOTE in l), "stash@{0}")
    return False, (f"your local edits clash with the new version: they are kept in {kept}, not applied "
                   f"(`drift git stash show -p {kept}`, then `drift git stash pop` and merge by hand)")


def status(repo=REPO, fetch=True, to="", force=False, main=False, stash=False):
    """Where the checkout stands and what an update would do. `refused` says why it can't. `target`
    names what it follows, `commit` the commit that is now (or `to`, one on the way to it).
    `failedHere`: the target is the commit an update went back from (failed.json); refused unless `force`.
    On a branch it follows the newest calendar release tag on its upstream (`releases`: only
    tested states reach a machine), the upstream's tip while none is there yet, or with `main`.
    `version` is the release tag, `since` the changes after it, `unreleased` those on the upstream
    after the newest release; `noRelease`: there is no release tag at all yet. `root`: the commands
    the update runs as root, as typed. `edited`: the tracked files with local edits, every one; they refuse
    the update unless `stash` (`drift update --stash`)."""
    tag, since = release_of(repo) if out(repo, "rev-parse", "--short", "HEAD") else ("", 0)
    info = {"repo": str(repo), "head": out(repo, "rev-parse", "--short", "HEAD"),
            "version": describe(repo, since=False), "release": tag, "since": since, "releases": False, "unreleased": 0, "noRelease": False, "root": [],
            "branch": "", "upstream": "", "pinned": "", "target": "", "commit": "", "targetVersion": "", "behind": 0,
            "ahead": 0, "entries": [], "manual": [], "commits": [], "steps": [], "resume": False, "refused": "", "checked": 0,
            "untested": False, "tested": "", "testedVersion": "", "testFailed": [], "failedHere": "", "edited": []}
    if not info["head"]:
        info["refused"] = f"{repo} is not a git checkout"
        return info
    if fetch:
        code, _, err = git(repo, "fetch", "--tags", "--prune", "--quiet", "origin", timeout=90)
        if code != 0:
            info["refused"] = "Could not reach origin: " + (err.splitlines() or ["git fetch failed"])[-1]
    fetched = Path(out(repo, "rev-parse", "--absolute-git-dir") or "/nonexistent") / "FETCH_HEAD"
    info["checked"] = int(fetched.stat().st_mtime) if fetched.exists() else 0
    if info["refused"]:
        return info
    info["branch"] = out(repo, "symbolic-ref", "--quiet", "--short", "HEAD")
    if info["branch"]:
        info["upstream"] = out(repo, "rev-parse", "--abbrev-ref", "--symbolic-full-name", "@{u}")
        if not info["upstream"]:
            info["refused"] = f"Branch {info['branch']} follows nothing on origin"
            return info
        target = info["upstream"]
        if not main:
            tags = calendar_tags(repo, target)
            if tags:
                info["releases"], target = True, tags[-1]
                tip, _ = whats_new(out(repo, "log", "--first-parent", f"--format={LOG_FORMAT}", f"{target}..{info['upstream']}"))
                info["unreleased"] = len(tip) or int(out(repo, "rev-list", "--count", f"{target}..{info['upstream']}") or 0)
            else:
                info["noRelease"] = not newest_tag(out(repo, "tag", "-l", "v*").splitlines())
    else:
        here = [t for t in out(repo, "tag", "--points-at", "HEAD").splitlines() if tag_key(t)]
        if not here:
            info["refused"] = (f"Not on a branch or a release tag (detached at {info['head']}). A change shown with `drift show`? "
                               "`drift show --back` takes it back")
            return info
        info["pinned"] = newest_tag(here)
        newest = newest_tag(out(repo, "tag", "-l", "v*").splitlines())
        target = newest if tag_key(newest) > tag_key(info["pinned"]) else info["pinned"]
    name, target = target, out(repo, "rev-parse", f"{target}^{{commit}}")
    if to:
        if git(repo, "merge-base", "--is-ancestor", to, target)[0] != 0:
            info["refused"] = f"{to[:10]} is not on {name}"
            return info
        target = out(repo, "rev-parse", f"{to}^{{commit}}")
    counts = out(repo, "rev-list", "--left-right", "--count", f"HEAD...{target}").split()
    info["ahead"], info["behind"] = (int(counts[0]), int(counts[1])) if len(counts) == 2 else (0, 0)
    info["edited"] = edited_files(repo)
    if info["edited"] and not stash:
        info["refused"] = edited_text(info["edited"])
    elif info["ahead"] and info["behind"]:
        info["refused"] = (f"{info['branch']} and {target} have split: {info['ahead']} commit(s) here are not there, "
                           f"{info['behind']} there are not here. Merge or rebase by hand")
    if info["behind"] == 0:
        info["steps"] = load_pending(repo)
        info["resume"] = bool(info["steps"])
        name_packages(info, repo, "HEAD")
        return info
    info["target"], info["commit"], info["targetVersion"] = name, target, describe(repo, target, dirty=False)
    failed = failed_data()
    if failed.get("commit") == target:
        info["failedHere"] = failed_text(repo, failed)
        if not force and not info["refused"]:
            info["refused"] = info["failedHere"]
    info["untested"] = untested(repo, target)
    if info["untested"]:
        info["testFailed"] = test_failed(repo, target)
        if not info["pinned"]:
            only = {out(repo, "rev-parse", f"{t}^{{commit}}") for t in calendar_tags(repo, target)} if info["releases"] else None
            info["tested"] = tested_on_the_way(repo, target, only=only)
            info["testedVersion"] = describe(repo, info["tested"], dirty=False) if info["tested"] else ""
    info["entries"], info["manual"] = whats_new(out(repo, "log", "--first-parent", f"--format={LOG_FORMAT}", f"HEAD..{target}"))
    info["commits"] = [dict(zip(("hash", "subject"), l.split("\x1f", 1)))
                       for l in out(repo, "log", "--no-merges", "--format=%h\x1f%s", f"HEAD..{target}").splitlines()]
    changes = name_status(out(repo, "diff", "--name-status", "-M", "HEAD", target))
    programs, login = programs_for(changes, repo, target)
    parts = parts_at(repo, target)
    kept = kept_at(repo, target, parts) if any(p.startswith(("bin/", "parts/")) for _, p in changes) else {}
    info["steps"] = [{**s, "title": STEP_TITLES[s["id"]]}
                     for s in derive(changes, parts, loads_at(repo, target), programs, login, kept, session_here())]
    name_packages(info, repo, target)
    return info


def name_packages(info, repo, ref):
    """The deps step of info["steps"] with what it installs at `ref`, and `root`: the commands that takes."""
    for s in info["steps"]:
        if s["id"] == "deps":
            s.update(deps_preview(repo, ref, parts_at(repo, ref)))
            info["root"] = [c for c in [deps.install_line(s["packages"], deps.distro()[0], asked=True)] if c]


def deps_preview(repo, ref, parts):
    """What the deps step will install, named before it runs: {"packages": [...], "byHand": [ids]}
    from the deps.json of `ref` against what is here. Empty lists when nothing is missing."""
    try:
        data = json.loads(out(repo, "show", f"{ref}:deps.json"))
    except ValueError:
        return {"packages": [], "byHand": []}
    dist, _ = deps.distro()
    store = (load_json(DRIFT_SETTINGS)[0] or {}) if DRIFT_SETTINGS.exists() else {}
    packages, by_hand = deps.would_install(data, parts, store, dist)
    return {"packages": packages, "byHand": by_hand, "pins": pin_changes(here_deps(repo), data)}


def here_deps(repo):
    try:
        return json.loads(out(repo, "show", "HEAD:deps.json") or "{}")
    except ValueError:
        return {}


def pin_changes(old, new):
    """The recipes whose pin moved between two deps.json: ["quickshell 0.3.2 → 0.3.3"]."""
    was = (old or {}).get("sources") or {}
    out_ = []
    for sid, s in ((new or {}).get("sources") or {}).items():
        a, b = was.get(sid) or {}, s
        for key in ("version", "commit"):
            if b.get(key) and a.get(key) and a[key] != b[key]:
                show = (lambda v: v[:10]) if key == "commit" else (lambda v: v)
                out_.append(f"{sid} {show(a[key])} → {show(b[key])}")
    return out_


# Running the steps

def emit(json_mode, step, state, text=""):
    """One step event: state running | ok | skipped | pending | failed."""
    if json_mode:
        print(json.dumps({"step": step, "title": STEP_TITLES.get(step, step), "state": state, "text": text}), flush=True)
    elif state != "running":
        level = {"ok": "ok", "skipped": "ok", "pending": "WARN", "failed": "FAIL"}[state]
        print(f"{level:4}  {STEP_TITLES.get(step, step)}" + (f": {text}" if text else ""), flush=True)


def tail(text, n=3):
    lines = [l for l in text.strip().splitlines() if l.strip()]
    return " | ".join(lines[-n:])


def drift(repo, *args, timeout=600):
    """The new version's own tool: steps after the pull run its code, not this process's."""
    try:
        r = subprocess.run([str(repo / "bin/drift"), *args], capture_output=True, text=True, timeout=timeout)
        return r.returncode, r.stdout + r.stderr
    except (OSError, subprocess.TimeoutExpired) as e:
        return 99, str(e)


def end_group(p, wait=5):
    """End the process group `p` (a Popen) leads and everything in it: SIGTERM, then SIGKILL what is left after `wait` s.
    A member the user may not signal (a root process under pkexec) is left: sudo passes the signal on."""
    for sig in (signal.SIGTERM, signal.SIGKILL):
        try:
            os.killpg(p.pid, sig)
        except (ProcessLookupError, PermissionError):
            return
        end = time.monotonic() + wait
        while time.monotonic() < end:
            p.poll()  # ended but not collected, it would still count as its group's member
            try:
                os.killpg(p.pid, 0)
            except (ProcessLookupError, PermissionError):
                return
            time.sleep(0.1)


def run_in_group(argv, timeout, capture):
    """(code, output) of `argv` run in a process group of its own, which is ended as a whole when it
    takes longer than `timeout` s (on a timeout only the direct child died, sudo/pkexec and apt
    went on and held the dpkg lock). `capture`: its output is returned, else it goes to this
    terminal, whose foreground the group gets for the time (sudo asks its password there)."""
    tty = None
    if not capture:
        try:
            tty = os.open("/dev/tty", os.O_RDWR | os.O_NOCTTY)
            if os.tcgetpgrp(tty) != os.getpgrp():
                os.close(tty)
                tty = None
        except OSError:
            tty = None
    pipe = subprocess.PIPE if capture else None
    try:
        p = subprocess.Popen(argv, process_group=0, stdout=pipe, stderr=subprocess.STDOUT if capture else None, text=True)
    except OSError as e:
        if tty is not None:
            os.close(tty)
        return 99, str(e)
    old = None
    if tty is not None:
        old = signal.signal(signal.SIGTTOU, signal.SIG_IGN)
        try:
            os.tcsetpgrp(tty, p.pid)
            os.killpg(p.pid, signal.SIGCONT)  # in case it read the terminal before it was its own
        except OSError:
            pass
    try:
        text, _ = p.communicate(timeout=timeout)
        return p.returncode, text or ""
    except subprocess.TimeoutExpired:
        end_group(p)
        try:
            text, _ = p.communicate(timeout=5)
        except subprocess.TimeoutExpired:
            text = ""
        return 99, (text or "") + f"\nstopped after {timeout:.0f} s, with everything it had started"
    finally:
        if tty is not None:
            try:
                os.tcsetpgrp(tty, os.getpgrp())
            except OSError:
                pass
            signal.signal(signal.SIGTTOU, old)
            os.close(tty)


def run_deps(repo, json_mode=False, listed=()):
    """(state, text) for the packages missing now; hand-built ones are left as pending, and so is a
    package that is not in `listed`, the ones the update named before it began. In a terminal the
    step says what it runs before it starts and the package manager's own output follows."""
    dist, _ = deps.distro()
    miss = deps.missing(deps.wanted())
    if not miss:
        return "skipped", "nothing missing"
    if not dist:
        return "pending", "missing " + ", ".join(e["id"] for e in miss) + " (`drift deps`)"
    pkg, hand = deps.split(miss, dist)
    more = [e for e in pkg if e[dist] not in listed]
    pkg = [e for e in pkg if e[dist] in listed]
    if pkg:
        argv = deps.install_argv(deps.install_line(list(dict.fromkeys(e[dist] for e in pkg)), dist, asked=True))
        if argv is None:
            return "failed", "no terminal to ask for the password and no pkexec: run `drift update` in a terminal"
        if not json_mode:
            print(f"      {STEP_TITLES['deps']}: {', '.join(e['id'] for e in pkg)} (a password may be asked)", flush=True)
        code, text = run_in_group(argv, DEPS_TIMEOUT_S, capture=json_mode)
        if code or deps.missing({e["id"] for e in pkg}):
            return "failed", tail(text) or "the package manager failed (its output is above)"
    left = (["to build: " + ", ".join(e["id"] for e in hand) + " (`drift deps --build <id>` shows the steps and asks)"] if hand else []) \
        + (["also missing: " + ", ".join(e["id"] for e in more) + " (`drift deps --install`)"] if more else [])
    if left:
        return "pending", "; ".join(left)
    return "ok", "installed " + ", ".join(e["id"] for e in pkg)


def fullscreen():
    """A fullscreen window has the focus (a game): no surface restarts now."""
    try:
        r = subprocess.run(["hyprctl", "-j", "activewindow"], capture_output=True, text=True, timeout=5)
        window = json.loads(r.stdout or "{}")
        return isinstance(window, dict) and bool(window.get("fullscreen"))
    except (OSError, ValueError, subprocess.TimeoutExpired):
        return False


def process_name(pid):
    """The kernel's name of a process; for a Python one the script it runs, so a part's helpers can
    name their scripts without allowing every Python program."""
    name = (PROC / pid / "comm").read_text().strip()
    if name.startswith("python"):
        args = (PROC / pid / "cmdline").read_text().split("\0")
        if len(args) > 1 and args[1] and not args[1].startswith("-"):
            return Path(args[1]).name
    return name


def unit_cgroup(unit):
    try:
        return subprocess.run(["systemctl", "--user", "show", "-p", "ControlGroup", "--value", unit],
                              capture_output=True, text=True, timeout=5).stdout.strip()
    except (OSError, subprocess.TimeoutExpired):
        return ""


def cgroup_pids(unit):
    """The processes in a unit's cgroup (its sub-cgroups too)."""
    cg = unit_cgroup(unit)
    pids = []
    if cg:
        for procs in (CGROUP_ROOT / cg.lstrip("/")).rglob("cgroup.procs"):
            try:
                pids += procs.read_text().split()
            except OSError:
                pass
    return pids


def cgroup_names(unit):
    """The names (process_name) of the programs in a unit's cgroup."""
    names = set()
    for pid in cgroup_pids(unit):
        try:
            names.add(process_name(pid))
        except OSError:
            pass
    return names


def main_pid(unit):
    try:
        return subprocess.run(["systemctl", "--user", "show", "-p", "MainPID", "--value", unit],
                              capture_output=True, text=True, timeout=5).stdout.strip()
    except (OSError, subprocess.TimeoutExpired):
        return ""


def parent_pid(pid):
    """The parent of a process, from /proc/<pid>/stat (its name, in brackets, may hold spaces)."""
    try:
        return (PROC / pid / "stat").read_text().rsplit(")", 1)[1].split()[1]
    except (OSError, IndexError):
        return ""


def cgroup_strangers(unit, helpers=()):
    """Programs a restart of the unit would end that the surface did not start for itself:
    a process descends from the unit's main `qs` (a `Process` of its QML, and what that runs) or is
    one the surface started detached, like an app from the bar, or a program `helpers` names. A
    `HOLDS` program counts even as its own child. Without a main PID every program counts."""
    pids = cgroup_pids(unit)
    main, inside = main_pid(unit), set(pids)
    parent = {pid: parent_pid(pid) for pid in pids}

    def own(pid):
        seen = set()
        while pid in inside and pid not in seen:
            if pid == main:
                return True
            seen.add(pid)
            pid = parent[pid]
        return False

    names = set()
    for pid in pids:
        try:
            name = process_name(pid)
        except OSError:
            continue
        if name in HOLDS or not own(pid):
            names.add(name)
    return sorted(names - CGROUP_OK - set(helpers))


def reload_meanwhile(unit, parts):
    """A restart that must wait: Quickshell's reload in the meantime, which brings most changes."""
    qs = next((q["qs"] for q in parts.values() if q.get("service") == unit and q.get("qs")), "")
    ok = bool(qs) and call_reload(qs)[0] == 0
    return ", reloaded meanwhile" if ok else ""


def runs_this_update(unit):
    """This process lives in the unit's cgroup: restarting it would end the update half way."""
    cg = unit_cgroup(unit)
    try:
        own = [l.split("::", 1)[1] for l in (PROC / "self/cgroup").read_text().splitlines() if "::" in l]
    except OSError:
        return False
    return bool(cg) and any(o == cg or o.startswith(cg + "/") for o in own)


def started_since(unit, since):
    """The unit (re)started after `since` (time.monotonic() before the pull), so it runs the new
    files already: drift-wallpaper ends itself when its file changes (exit 75)."""
    if since is None:
        return False
    try:
        r = subprocess.run(["systemctl", "--user", "show", "-p", "ActiveEnterTimestampMonotonic", "--value", unit],
                           capture_output=True, text=True, timeout=5)
        return int(r.stdout.strip() or 0) / 1e6 >= since
    except (OSError, ValueError, subprocess.TimeoutExpired):
        return False


def restart_unit(unit, reset=False):
    """A restart that waits at most RESTART_S; `reset` clears a failed state first (the way back)."""
    try:
        if reset:
            subprocess.run(["systemctl", "--user", "reset-failed", unit], capture_output=True, timeout=10)
        return subprocess.run(["systemctl", "--user", "restart", unit], capture_output=True, timeout=RESTART_S).returncode == 0
    except (OSError, subprocess.TimeoutExpired):
        return False


def run_restart(units, parts, programs=(), login=(), since=None, helpers=None):
    return restart_units(units, parts, programs, login, since, helpers)[:2]


def restart_units(units, parts, programs=(), login=(), since=None, helpers=None):
    """(state, text, [units that run the new files now]): restart the running `units`; one that is not running stays off. A surface waits while a
    fullscreen window has the focus or a program of another kind would end with it; a service
    (`programs`) restarts with what it started (its own children) and draws no window, so neither
    holds it: left on its old program, it keeps doing what the update fixed. A unit this update runs in waits for
    a restart by hand. `login`: the programs only a new login runs again, named. `helpers`
    {surface: [program]}: the surface restarts for a changed helper only while one of them runs in
    its cgroup (the bar's drift-nm-agent), else it is left alone."""
    on_demand = {p.get("service") for p in parts.values() if p.get("onDemand")}
    own_helpers = {u: [h for _, h in hs] for u, hs in helpers_by_unit(parts).items()}
    done, fresh, later = [], [], []
    busy = fullscreen()
    for u in units:
        try:
            active = subprocess.run(["systemctl", "--user", "is-active", u], capture_output=True, text=True, timeout=5).stdout.strip()
        except (OSError, subprocess.TimeoutExpired):
            active = ""
        if active != "active":
            continue
        if u in (helpers or {}) and not set(helpers[u]) & cgroup_names(u):
            continue
        if runs_this_update(u):
            later.append(f"{u} (this update runs in it)")
        elif u in programs:
            if started_since(u, since):
                fresh.append(u)
            elif restart_unit(u):
                done.append(u)
            else:
                later.append(f"{u} (restart failed)")
        elif u in on_demand:
            later.append(f"{u} (new code when it next opens)")
        elif busy:
            later.append(f"{u} (a fullscreen window has the focus)" + reload_meanwhile(u, parts))
        elif strangers := cgroup_strangers(u, own_helpers.get(u, [])):
            later.append(f"{u} ({', '.join(strangers)} would end with it)" + reload_meanwhile(u, parts))
        elif restart_unit(u):
            done.append(u)
        else:
            later.append(f"{u} (restart failed)")
    said = (["restarted " + ", ".join(done)] if done else []) \
        + ([", ".join(fresh) + " had restarted on the new version already"] if fresh else []) \
        + ([", ".join(login) + ": the new version runs from the next login"] if login else [])
    if later:
        return "pending", "; ".join(said + ["restart pending: " + "; ".join(later) + " (`systemctl --user restart <unit>`)"]), done + fresh
    return (("ok", "; ".join(said)) if done or fresh or login else ("skipped", "none of them runs")) + (done + fresh,)


def unit_state(unit):
    """(ActiveState, MainPID) of a user unit, ("", "") when systemctl does not answer. A unit left
    inactive because its Condition*= does not hold (drift-heal without the NVIDIA driver) is
    "skipped": not needed here, so not broken."""
    try:
        r = subprocess.run(["systemctl", "--user", "show", "-p", "ActiveState", "-p", "MainPID", "-p", "ConditionResult", unit],
                           capture_output=True, text=True, timeout=5)
    except (OSError, subprocess.TimeoutExpired):
        return "", ""
    d = dict(l.split("=", 1) for l in r.stdout.splitlines() if "=" in l)
    state = d.get("ActiveState", "")
    return ("skipped" if state == "inactive" and d.get("ConditionResult") == "no" else state), d.get("MainPID", "")


def answers(qs):
    """A running Quickshell config lists its IPC targets: it loaded and its event loop runs."""
    try:
        r = subprocess.run(["qs", "-c", qs, "ipc", "show"], capture_output=True, text=True, timeout=10)
        return r.returncode == 0 and "target" in r.stdout
    except (OSError, subprocess.TimeoutExpired):
        return False


STATES = {"activating": "it stopped and systemd is starting it again", "failed": "it failed",
          "inactive": "it stopped", "deactivating": "it is stopping"}


def health(units, parts, settle=SETTLE_S):
    """[(unit, why)] of the restarted `units` that do not run `settle` s later: not active, or a
    new main PID (it ended and systemd started it again), or, for a surface, no IPC answer. A
    surface whose unit runs a program that starts Quickshell only while it shows something
    (`runs_qs` of its unit) has no IPC to answer in between: active is enough."""
    from .registry import runs_qs, unit_text
    surfaces = {q["service"]: q["qs"] for q in parts.values() if q.get("qs") and q.get("service") and runs_qs(unit_text(q["service"]))}
    first = {u: unit_state(u) for u in units}
    time.sleep(settle)
    down = []
    for u in units:
        state, pid = unit_state(u)
        if state == "skipped":
            continue
        if state != "active":
            down.append((u, STATES.get(state, state or "no answer from systemd")))
        elif pid != first[u][1]:
            down.append((u, "it ended and was started again"))
        elif u in surfaces and not answers(surfaces[u]):
            down.append((u, "it does not answer (`qs -c " + surfaces[u] + " ipc show`)"))
    return down


def enable_unit(unit):
    """`systemctl --user enable --now`: (ok, what systemctl said)."""
    try:
        r = subprocess.run(["systemctl", "--user", "enable", "--now", f"{unit}.service"], capture_output=True, text=True, timeout=RESTART_S)
        return r.returncode == 0, (r.stderr or r.stdout).strip()
    except (OSError, subprocess.TimeoutExpired) as e:
        return False, str(e)


def run_enable(step):
    """The new parts' units enabled and started, but not a part switched off here (`drift parts
    off`); then Hyprland's config once more, so the binds `drift.on(<part>)` guards are there."""
    from .registry import off_ids
    off = set(off_ids())
    started, failed, skipped = [], [], []
    for pid, unit in zip(step["parts"], step["units"]):
        if pid in off:
            skipped.append(pid)
            continue
        ok, said = enable_unit(unit)
        (started if ok else failed).append(unit if ok else f"{unit} ({said[:120] or 'failed'})")
    said = (["enabled and started " + ", ".join(started)] if started else []) \
        + ([", ".join(skipped) + " switched off here"] if skipped else [])
    if started and os.environ.get("HYPRLAND_INSTANCE_SIGNATURE"):
        problem = hypr.release()
        said.append(f"Hyprland: {problem}" if problem else "Hyprland's config reloaded")
    if failed:
        return "failed", "; ".join(said + ["could not start " + "; ".join(failed)])
    return ("ok" if started else "skipped"), "; ".join(said) or "nothing to start"


def run_step(step, repo, parts, since=None, json_mode=False):
    sid = step["id"]
    if sid == "deps":
        return run_deps(repo, json_mode, step.get("packages", []))
    if sid == "restart":
        return run_restart(step["units"], parts, step.get("programs", []), step.get("login", []), since, step.get("helpers", {}))
    if sid == "enable":
        return run_enable(step)
    if sid == "session":
        return "pending", "the \"Hyprland (Drift)\" session files changed: install them again (`drift setup`)"
    args = {"install": ["install"], "migrate": ["migrate"], "apply": ["apply", "--reload"], "theme": ["theme"],
            "reload": ["reload"], "doctor": ["doctor", "-q"]}[sid]
    code, text = drift(repo, *args)
    if code != 0:
        return "failed", tail(text) or f"drift {' '.join(args)} exited with {code}"
    if sid == "migrate":
        moved = [l[6:].split(" (`drift reload", 1)[0] for l in text.splitlines() if "settings keys:" in l[:20]]
        if moved:
            return "ok", moved[0]
    warns = [l[6:] for l in text.splitlines() if l.startswith("WARN")]
    return "ok", (f"{len(warns)} warning(s), e.g. {warns[0]}" if warns else "")


def run_steps(repo, steps, parts, json_mode, since=None, done=lambda rest: None, revive=()):
    """Run `steps` in order: (exit code, [(unit, why)] of the units that did not come up after the
    restart step). `done(rest)` after each step with the steps still owed. `revive`: units to
    start again although they do not run now (the way back starts the ones that failed)."""
    for n, step in enumerate(steps):
        emit(json_mode, step["id"], "running", step["why"])
        if step["id"] == "restart":
            revived = [u for u in revive if restart_unit(u, reset=True)]
            units = [u for u in step["units"] if u not in revive]
            state, text, up = restart_units(units, parts, step.get("programs", []), step.get("login", []), since, step.get("helpers", {}))
            if revived:
                up = revived + up
                text = "; ".join(t for t in ("started again " + ", ".join(revived), "" if state == "skipped" else text) if t)
                state = "ok" if state == "skipped" else state
        else:
            (state, text), up = run_step(step, repo, parts, since, json_mode), []
        emit(json_mode, step["id"], state, text)
        if state == "failed":
            return 1, []
        if up:
            emit(json_mode, "health", "running", ", ".join(up))
            down = health(up, parts)
            if down:
                emit(json_mode, "health", "failed", "; ".join(f"{u}: {why}" for u, why in down))
                return 1, down
            emit(json_mode, "health", "ok", "running: " + ", ".join(up))
        done(steps[n + 1:])
    return 0, []


def swapping_hypr(repo, frm, to):
    """True when moving the checkout from `frm` to `to` changes a file Hyprland loads (hypr/)."""
    return any(p.startswith("hypr/") for _, p in name_status(out(repo, "diff", "--name-status", "--no-renames", frm, to)))


def move_checkout(repo, to, *git_args):
    """git `git_args`, which moves the checkout to `to`: (exit code, git's stderr, what Hyprland
    said). When it changes hypr/, Hyprland's autoreload is held meanwhile and the config reloaded
    once after: a reload between git's unlink and create of a file ran Hyprland on its own
    defaults. The reload also runs when git refused, as the hold must end either way."""
    held = swapping_hypr(repo, "HEAD", to) and hypr.hold()
    code, _, err = git(repo, *git_args)
    said = ""
    if held:
        problem = hypr.release()
        said = f"; Hyprland: {problem}" if problem else "; Hyprland's config reloaded"
    return code, err, said


def go_back(repo, frm, json_mode, down=()):
    """Return the checkout to `frm`, the commit an update came from, and run what that needs:
    install, apply, theme and the restarts of the files that differ, the units in `down` and every
    other one of them that failed started again, then doctor. Never deps or migrate: a package
    installed stays, and settings keys the new version carried over stay where it put them (there
    is no migration backwards); the old version reads its defaults for a key it does not know."""
    here = out(repo, "rev-parse", "HEAD")
    if not frm or not out(repo, "rev-parse", "--verify", "--quiet", frm + "^{commit}"):
        emit(json_mode, "back", "failed", f"the commit before the update ({frm or 'unknown'}) is not in this checkout")
        return 1
    emit(json_mode, "back", "running", f"to {describe(repo, frm, dirty=False)}")
    if down and here:
        # The next update would pull the same commit, restart, fail and come back again.
        remember_failed(here, "; ".join(f"{u}: {why}" for u, why in down))
    if out(repo, "symbolic-ref", "--quiet", "HEAD"):
        code, err, said = move_checkout(repo, frm, "reset", "--keep", "--quiet", frm)
    else:
        code, err, said = move_checkout(repo, frm, "checkout", "--quiet", frm)
    if code != 0:
        emit(json_mode, "back", "failed", (tail(err) or "git refused") + said)
        return 1
    save_pending(repo, frm, [])
    changes = name_status(out(repo, "diff", "--name-status", "-M", here, frm))
    programs, login = programs_for(changes, repo, frm)
    parts = parts_at(repo, frm)
    kept = kept_at(repo, frm, parts) if any(p.startswith(("bin/", "parts/")) for _, p in changes) else {}
    steps = [s for s in derive(changes, parts, loads_at(repo, frm), programs, login, kept, session_here()) if s["id"] not in ("deps", "migrate")]
    named = [s for s in steps if s["id"] == "restart"]
    # What did not come up (failed, or still in its restart loop) and what else of them failed.
    revive = list(dict.fromkeys([u for u, _ in down] + [u for s in named for u in s["units"] if unit_state(u)[0] == "failed"]))
    if revive and not named:
        steps.insert(len(steps) - 1, {"id": "restart", "why": ", ".join(revive), "units": [], "programs": [], "login": [], "helpers": {}})
    code, still = run_steps(repo, steps, parts, json_mode, revive=revive)
    now = describe(repo)
    if code or still:
        emit(json_mode, "back", "failed", f"now {now}, but not healthy: " + ("; ".join(f"{u}: {why}" for u, why in still) or "a step failed")
             + " (`drift logs <unit>`)" + said)
        return 1
    emit(json_mode, "back", "ok", f"now {now} again" + (f", where {', '.join(u for u, _ in down)} runs" if down else "")
         + "; settings the newer version carried over stay as they are" + said)
    return 0


UNTESTED = ("the full `drift test` has not passed on {version} on this machine: `drift update --test` tests it "
            "first (`drift update --untested` updates anyway)")


def run_test(repo, commit, version, json_mode):
    """`drift update --test`: the full `drift test` of the commit the update goes to, in a
    clean copy, as `drift test --fresh` runs it (the same record and stamp). True when it passed."""
    from . import testing
    emit(json_mode, "test", "running", version)
    seen = {"ok": 0, "FAIL": 0, "at": 0.0}

    def progress(line):
        level = line.split(" ", 1)[0]
        if level in ("ok", "FAIL"):
            seen[level] += 1
        if time.monotonic() - seen["at"] >= 2:
            seen["at"] = time.monotonic()
            emit(json_mode, "test", "running", f"{seen['ok']} passed" + (f", {seen['FAIL']} failed" if seen["FAIL"] else ""))
    state = testing.test_commit(commit, out(repo, "rev-parse", f"{commit}^{{tree}}"), repo=repo,
                                on_line=progress if json_mode else None)
    if state["passed"]:
        emit(json_mode, "test", "ok", f"passed on {version}")
        return True
    emit(json_mode, "test", "failed", f"{', '.join(state['failed']) or 'see the log'}  ·  {state['log']}")
    return False


def may_run(root, json_mode, yes=False, allow=()):
    """True when the update may run the commands `root` as root: there are none, `--yes`, each one is in
    `allow` (Settings → Updates passes the ones it showed), or a yes in the terminal. Without a
    terminal nobody can answer: the update stops before it changed anything and says how to go on."""
    if not root:
        return True
    if not json_mode:
        print("This update runs as root:")
        for c in root:
            print(f"  {c}")
    if yes or set(root) <= set(allow):
        return True
    if json_mode or not sys.stdin.isatty():
        emit(json_mode, "fetch", "failed", f"It needs a yes to run as root: {'; '.join(root)}. Nothing changed "
             "(`drift update` in a terminal asks, `--yes` says it in a script)")
        return False
    from .setup import ask
    if ask("Run it and update"):
        return True
    print("Nothing changed.")
    return False


def update(repo=REPO, json_mode=False, check=False, fetch=True, back=False, force_untested=False, test=False, force=False,
           main=False, stash=False, yes=False, allow=()):
    if check:
        info = status(repo, fetch, main=main)
        if json_mode:
            print(json.dumps(info))
        else:
            print_check(info)
        return 1 if info["refused"] else 0
    if back:
        frm = pending_data(repo).get("from", "")
        if frm:
            go_back(repo, frm, json_mode)
            return 1  # the update did not happen either way
        frm = pending_data(repo, MOVED).get("from", "")
        if not frm:
            emit(json_mode, "back", "failed", "no update here to go back from: this version was not reached by `drift update`")
            return 1
        return go_back(repo, frm, json_mode)
    emit(json_mode, "fetch", "running")
    info = status(repo, fetch, force=force, main=main, stash=stash)
    if info["refused"]:
        emit(json_mode, "fetch", "failed", info["refused"])
        return 1
    newest = ""
    if info["untested"] and not force_untested and not test:
        if not info["tested"]:
            emit(json_mode, "fetch", "failed", UNTESTED.format(version=info["targetVersion"]))
            return 1
        # Main moved on after the full run: as far as the code that passed.
        newest, info = info["targetVersion"], status(repo, fetch=False, to=info["tested"], force=force, main=main, stash=stash)
        if info["refused"]:
            emit(json_mode, "fetch", "failed", info["refused"])
            return 1
    if not may_run(info["root"], json_mode, yes, allow):
        return 1
    steps = info["steps"]
    since = None  # a resumed update restarts every running service it still owes
    frm = pending_data(repo).get("from", "")
    if info["behind"]:
        emit(json_mode, "fetch", "ok", f"{info['behind']} new commit(s), {info['targetVersion']}"
             + (f", tested here ({newest} not yet)" if newest else ""))
        to = info["commit"]
        if info["untested"] and test and not force_untested and not run_test(repo, to, info["targetVersion"], json_mode):
            return 1
        emit(json_mode, "pull", "running")
        frm = out(repo, "rev-parse", "HEAD")
        stashed = bool(info["edited"])
        if stashed:
            problem = stash_push(repo)
            if problem:
                emit(json_mode, "pull", "failed", f"could not put the local edits aside: {problem}")
                return 1
        save_pending(repo, to, steps, frm)
        since = time.monotonic()
        if info["pinned"]:
            code, err, said = move_checkout(repo, to, "checkout", "--quiet", info["target"])
        else:
            # The commit looked at, not the branch: it may have moved since.
            code, err, said = move_checkout(repo, to, "merge", "--ff-only", "--quiet", to)
        popped, back_text = stash_pop(repo) if stashed else (True, "")
        if code != 0:
            save_pending(repo, to, [])
            emit(json_mode, "pull", "failed", (tail(err) or "git refused") + said + (f"; {back_text}" if back_text else ""))
            return 1
        write_atomic(MOVED, json.dumps({"repo": str(repo), "from": frm, "to": to}))
        emit(json_mode, "pull", "ok" if popped else "pending", f"now {describe(repo)}{said}" + (f"; {back_text}" if back_text else ""))
    elif steps:
        emit(json_mode, "fetch", "ok", f"finishing the update to {info['version']}")
    else:
        emit(json_mode, "fetch", "ok", f"{describe(repo)} is the newest release" + unreleased_text(info) if info["releases"]
             else f"{describe(repo)} is the newest")
    steps = with_links(steps, repo)
    if not steps:
        return 0
    to = out(repo, "rev-parse", "HEAD")
    parts = parts_at(repo, "HEAD")
    code, down = run_steps(repo, steps, parts, json_mode, since, lambda rest: save_pending(repo, to, rest, frm))
    if down and frm:
        # A part that ran before the update does not run on it: back to where it ran.
        go_back(repo, frm, json_mode, down)
        return 1
    if code:
        if frm and not json_mode:
            print(f"      `drift update` runs the rest; `drift update --back` returns to {describe(repo, frm, dirty=False)}")
        return 1
    if failed_data().get("commit") == to:
        FAILED.unlink(missing_ok=True)  # --force, and it came up this time
    if info["manual"]:
        emit(json_mode, "manual", "pending", "; ".join(info["manual"]))
    return 0


def print_check(info):
    if info["refused"]:
        print(f"FAIL  {info['refused']}")
        return
    where = (f"pinned to {info['pinned']}" if info["pinned"] else f"{info['branch']}, following the releases on {info['upstream']}"
             if info["releases"] else f"{info['branch']}, following {info['upstream']}" + (", no release yet" if info["noRelease"] else ""))
    print(f"Drift {info['version']}" + (f" (+{info['since']})" if info["since"] else "") + f" ({where})")
    if info["resume"]:
        print("The last update stopped; `drift update` runs what is left:")
    elif not info["behind"]:
        print("ok    up to date" + (f" ({info['ahead']} commit(s) of your own not on origin)" if info["ahead"] and not info["releases"] else "")
              + unreleased_text(info))
        return
    else:
        print(f"\nNew: {info['targetVersion']}, {len(info['entries']) or info['behind']} change(s) since yours:")
        for e in info["entries"]:
            print(f"  - {e}")
        if not info["entries"]:
            for c in info["commits"]:
                print(f"  {c['hash']} {c['subject']}")
        if info["manual"]:
            print("\nBy hand after the update:")
            for m in info["manual"]:
                print(f"  - {m}")
        if info["untested"]:
            print("\nWARN  " + UNTESTED.format(version=info["targetVersion"])
                  + (f"; the full test failed there: {', '.join(info['testFailed'])}" if info["testFailed"] else ""))
            if info["tested"]:
                print(f"      `drift update` goes as far as {info['testedVersion']}, which passed")
        print("\n`drift update` will:")
    for s in info["steps"]:
        print(f"  {s['title']}" + ("" if s["why"] == "always" else f"  ({s['why']})"))
        if s.get("packages"):
            print("    installs: " + ", ".join(s["packages"]))
        if s.get("byHand"):
            print("    to build: " + ", ".join(s["byHand"]) + " (`drift deps --build <id>` shows the steps and asks)")
        if s.get("pins"):
            print("    new recipe pins: " + ", ".join(s["pins"]) + " (`drift deps --build <id>`)")
    if info["root"]:
        print("\nAs root, after it asked:")
        for c in info["root"]:
            print(f"  {c}")


def unreleased_text(info):
    n = info.get("unreleased") or 0
    return f"; {n} newer change(s) on {info['upstream']} not released yet (`drift update --main` takes them)" if n else ""


def version_cmd(json_mode=False):
    """`drift version`: the version running, as Settings shows it. --json: with what the machine runs
    (computer, system, kernel, Hyprland, Quickshell, Qt and the commit: Settings → Updates → About)."""
    if json_mode:
        from .report import about
        print(json.dumps(about()))
        return 0
    print(f"Drift {describe(REPO)}")
    return 0


def update_cmd(rest, allow=()):
    kw = dict(json_mode="--json" in rest, check="--check" in rest, fetch="--no-fetch" not in rest, back="--back" in rest,
              force_untested="--untested" in rest, test="--test" in rest, force="--force" in rest, main="--main" in rest, stash="--stash" in rest,
              yes="--yes" in rest, allow=allow)
    if kw["check"]:
        return update(**kw)
    try:
        with update_lock(" ".join(["drift update", *rest])):
            return update(**kw)
    except Busy as b:
        emit(kw["json_mode"], "back" if kw["back"] else "fetch", "failed", busy_text(b))
        return 1
