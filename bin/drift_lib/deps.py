"""`drift deps`: the programs Drift needs from the distro, from deps.json (one list for every machine:
what each program is and how each distro installs it). Who needs one is the parts' business: a part
names the entries it runs in its part.json `needs` (`needed_by`).

Prints what is missing here and the one install command; `--install` runs it. A program the distro
has no package for (grimblast and awww on Ubuntu, the icon font) comes with a source recipe that is
printed, never run by itself. So does one that is installed but older than its `minVersion` (Ubuntu
26.04's hypridle and nwg-displays): "build it", with the recipe. `drift deps --build <id>`
runs one recipe when the user asks for it: it shows the steps, asks once, runs them with
their own sudo, removes its build folder and checks the version it built.
"""
import collections
import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

from .common import load_json, report
from .paths import DRIFT_CACHE, DRIFT_SETTINGS, HOME, LIVE, REPO

DEPS = REPO / "deps.json"
DISTROS = ("arch", "ubuntu")


def load():
    return json.loads(DEPS.read_text())


def needed_by(parts):
    """{deps.json id: [ids of the parts that need it]}, from the parts' part.json `needs`."""
    out = {}
    for p in parts:
        for n in p.get("needs", []):
            if isinstance(n, str):
                out.setdefault(n, []).append(p["id"])
    return out


def not_needed_here(store=None):
    """{deps.json id: [part ids]} for the programs only parts that don't need them here name: a part
    switched off (~/.config/drift/off) or whose `needsWhen` doesn't hold (drift · Games off,
    so no plasma-workspace). A program no part names stays needed."""
    from .registry import all_parts, needs_here, off_ids, registry
    if store is None:
        from .settings import load_store
        store = load_store(DRIFT_SETTINGS)[0] or {}
    off = set(off_ids())
    parts = all_parts(registry())
    used = needed_by([p for p in parts if p["id"] not in off and needs_here(p, store)])
    return {n: pids for n, pids in needed_by(parts).items() if n not in used}


def optional_ids(data=None):
    """The deps.json ids marked optional: no part needs them, `drift deps` never installs them."""
    return {e["id"] for e in (data or load())["deps"] if e.get("optional")}


def wanted(store=None):
    """The deps.json ids to have here: all but not_needed_here's and the optional ones."""
    data = load()
    skip = not_needed_here(store)
    return {e["id"] for e in data["deps"]} - set(skip) - optional_ids(data)


def would_install(data, parts, store, dist):
    """What an update brings the packages of: ({package names apt/pacman would install, ids to build by
    hand}) for the programs of `data` (a deps.json of the new version) that `parts` (the new version's,
    as {id: part.json}) need here and that are missing now. Parts switched off here and a `needsWhen`
    that does not hold count out, as in not_needed_here."""
    from .registry import needs_here, off_ids
    off = set(off_ids())
    every = [dict(p, id=i) for i, p in parts.items()]
    used = needed_by([p for p in every if p["id"] not in off and needs_here(p, store)])
    skip = {n for n in needed_by(every) if n not in used}
    miss = [e for e in data["deps"] if e["id"] not in skip and not e.get("optional") and not present(e)]
    if not dist:
        return [], [e["id"] for e in miss]
    pkg, hand = split(miss, dist)
    return list(dict.fromkeys(e[dist] for e in pkg)), [e["id"] for e in hand]


def distro():
    """('arch' | 'ubuntu' | None, pretty name) from os-release (DRIFT_OS_RELEASE points tests elsewhere)."""
    path = Path(os.environ.get("DRIFT_OS_RELEASE") or "/etc/os-release")
    fields = {}
    try:
        for line in path.read_text().splitlines():
            k, _, v = line.partition("=")
            fields[k] = v.strip().strip('"')
    except OSError:
        return None, "unknown system"
    ids = [fields.get("ID", "")] + fields.get("ID_LIKE", "").split()
    name = fields.get("PRETTY_NAME") or fields.get("NAME") or "unknown system"
    if "arch" in ids:
        return "arch", name
    if "ubuntu" in ids or "debian" in ids:
        return "ubuntu", name
    return None, name


def has_font(family):
    if shutil.which("fc-list"):
        out = subprocess.run(["fc-list", ":", "family"], capture_output=True, text=True).stdout
        return any(family in line.split(",") for line in out.splitlines()) or family in out
    return False


def present(entry):
    c = entry["check"]
    if "command" in c:
        return shutil.which(c["command"]) is not None
    if "anyPath" in c:
        # DRIFT_SYSROOT points tests at a fake system.
        root = os.environ.get("DRIFT_SYSROOT", "")
        return any(Path(str(HOME) + p[1:] if p.startswith("~") else root + p).exists() for p in c["anyPath"])
    if "font" in c:
        return has_font(c["font"])
    return False


def version_of(text):
    """The first dotted version in a program's `--version` output, as a tuple of ints (None: none)."""
    m = re.search(r"\d+(?:\.\d+)+", text)
    return tuple(int(x) for x in m.group(0).split(".")) if m else None


def too_old(entry, run_version=None):
    """The version found when entry's `minVersion` ({argv, min}) is not met, else None. Not asked when
    the program is not there, or says no version (a check that cannot answer says nothing)."""
    mv = entry.get("minVersion")
    if not mv or not present(entry):
        return None
    if run_version is None:
        try:
            r = subprocess.run(mv["argv"], capture_output=True, text=True, timeout=10)
        except (OSError, subprocess.TimeoutExpired):
            return None
        text = r.stdout + r.stderr
    else:
        text = run_version(mv["argv"])
    found = version_of(text)
    want = version_of(mv["min"])
    return ".".join(map(str, found)) if found and found < want else None


def outdated(ids=None, run_version=None):
    """[(entry, version found)] for the entries here that are older than their `minVersion`."""
    return [(e, v) for e in load()["deps"] if (ids is None or e["id"] in ids) and (v := too_old(e, run_version))]


def missing(ids=None, dist=None):
    """Entries not present here; `ids` limits to those entries."""
    return [e for e in load()["deps"] if (ids is None or e["id"] in ids) and not present(e)]


def split(entries, dist):
    """(entries with a package, entries to build by hand) for a distro."""
    pkg = [e for e in entries if e.get(dist) and not (dist == "arch" and e.get("aur"))]
    hand = [e for e in entries if e not in pkg]
    return pkg, hand


def command(entries, dist):
    return install_line(list(dict.fromkeys(e[dist] for e in split(entries, dist)[0])), dist)


def install_line(pkgs, dist, asked=False):
    """The command that installs the packages `pkgs`, None without any. `asked`: the user has said yes to
    it already (`drift update`), so pacman does not ask again; apt-get never does."""
    if not pkgs:
        return None
    return ("sudo pacman -S --needed " + ("--noconfirm " if asked else "") if dist == "arch" else "sudo apt-get install -y ") + " ".join(pkgs)


def install_argv(cmd, tty=None):
    """The install command as run: in a terminal sudo asks; without one (the settings page,
    `drift update`) `sudo -n` where it needs no password, else the password dialog (pkexec,
    drift-polkit). pacman can't ask either way."""
    argv = cmd.split()
    if (sys.stdin.isatty() if tty is None else tty):
        return argv
    if argv[1] == "pacman" and "--noconfirm" not in argv:
        argv.append("--noconfirm")
    if shutil.which("sudo") and subprocess.run(["sudo", "-n", "true"], capture_output=True).returncode == 0:
        return ["sudo", "-n"] + argv[1:]
    if not shutil.which("pkexec"):
        return None
    return ["pkexec"] + argv[1:]


def as_json(data, dist, name, miss, skip=()):
    """`drift deps --json`: every entry, whether it is here and needed here, and the install command."""
    gone = {e["id"] for e in miss}
    return {
        "system": name,
        "distro": dist,
        "deps": [{"id": e["id"], "what": e["what"], "without": e["without"],
                  "installed": present(e) if e["id"] in skip or e.get("optional") else e["id"] not in gone,
                  "neededHere": e["id"] not in skip and not e.get("optional"), "optional": bool(e.get("optional")),
                  "package": (e.get(dist) or "") if dist else "", "byHand": bool(dist) and e in split([e], dist)[1]}
                 for e in data["deps"]],
        "command": command(miss, dist) if dist else None,
        "recipes": [l for e in (split(miss, dist)[1] if dist else []) for l in recipe(e, data["sources"], dist)],
    }


def hint(ids):
    """For doctor: the fix for the missing ones among `ids`, as text; None when nothing is missing."""
    miss = missing(set(ids))
    if not miss:
        return None
    dist, _ = distro()
    names = ", ".join(e["id"] for e in miss)
    if not dist:
        return f"{names} (`drift deps` lists the packages)"
    cmd = command(miss, dist)
    hand = split(miss, dist)[1]
    out = f"`{cmd}`" if cmd else ""
    if hand:
        out += (" and " if out else "") + "`drift deps` for " + ", ".join(e["id"] for e in hand)
    return out


def pinned(source, step):
    """A recipe step with its pin filled in: `{version}` and `{commit}` from the source's
    fields, so the pin is data that `drift deps` and doctor compare, not only text."""
    for key in ("version", "commit"):
        if source.get(key):
            step = step.replace("{" + key + "}", source[key])
    return step


def builds(e, sources):
    """The version entry e's recipe builds (its source's `version`), None without one."""
    s = sources.get(e.get("source") or "") or {}
    return s.get("version")


def behind_recipe(dist, ids=None, run_version=None):
    """[(entry, version here, version the recipe builds)]: a program built by hand here (no package
    for this distro) that is older than its recipe's pin, while it still meets `minVersion` (that one
    is `outdated`'s). Only entries with a `minVersion` say their version."""
    data = load()
    out = []
    for e in data["deps"]:
        if (ids is not None and e["id"] not in ids) or not e.get("minVersion") or (dist and e.get(dist)):
            continue
        want = builds(e, data["sources"])
        if not want or not present(e):
            continue
        found = found_version(e, run_version)
        if found and found < version_of(want) and not too_old(e, run_version):
            out.append((e, ".".join(map(str, found)), want))
    return out


def found_version(e, run_version=None):
    argv = e["minVersion"]["argv"]
    if run_version is None:
        try:
            r = subprocess.run(argv, capture_output=True, text=True, timeout=10)
        except (OSError, subprocess.TimeoutExpired):
            return None
        text = r.stdout + r.stderr
    else:
        text = run_version(argv)
    return version_of(text)


def recipe(e, sources, dist):
    s = sources[e["source"]] if e.get("source") else None
    aur = bool(e.get("aur")) and dist == "arch"
    if aur and s and not s.get("arch"):
        s = None  # the steps are Ubuntu's
    lines = [f"  {e['id']}: " + (s["title"] if s else ("AUR package " + e[dist] if aur else "no package"))]
    if aur:
        lines.append(f"    AUR, with your helper: yay -S {e['arch']}" + ("; or without one:" if s else ""))
    if s:
        if s.get("needs"):
            lines.append("    needs: " + ", ".join(s["needs"]))
        # By hand the build folder is the user's own; `drift deps --build` sets $tmp itself.
        if any("$tmp" in step for step in s["steps"]):
            lines.append("    $ tmp=$(mktemp -d)")
        lines += [f"    $ {pinned(s, step)}" for step in s["steps"]]
        if s.get("note"):
            lines.append("    (" + s["note"] + ")")
    return lines


def drop_shadowing_units():
    """Drift's unit for a program whose package has none (part.json `fallbackUnits`) is linked by
    `drift install`, on a first install before the package is there. Where the package brings its
    own, the link goes, or it would win over it."""
    from .common import run
    from .install import into_repo
    from .paths import UNITS
    from .registry import all_parts, registry, system_unit
    links = [UNITS / f"{u}.service" for p in all_parts(registry()) for u in p.get("fallbackUnits", []) if system_unit(u)]
    links = [l for l in links if l.is_symlink() and into_repo(l, os.readlink(l))]  # a masked unit is a link too
    for l in links:
        l.unlink()
        report("ok", f"removed Drift's {l.name}: the package brings its own")
    if links and LIVE:
        run(["systemctl", "--user", "daemon-reload"])


def deps_cmd(rest):
    """`drift deps`: ok/WARN/FAIL lines (report), each missing or too old program a FAIL (with
    --install a WARN: only an install that failed is one there); the install
    command and the by-hand recipes follow as plain text. 1 with a FAIL line, else 0."""
    data = load()
    dist, name = distro()
    skip = not_needed_here()
    optional = optional_ids(data)
    miss = missing(set(e["id"] for e in data["deps"]) - set(skip) - optional)
    if "--json" in rest:
        print(json.dumps(as_json(data, dist, name, miss, skip)))
        return 0
    if not dist:
        report("FAIL", f"{name}: not Arch or Ubuntu/Debian. Packages are in deps.json.")
        return 1
    installing = "--install" in rest
    for n, pids in skip.items():
        report("ok", f"not needed here: {n} ({', '.join(pids)} off or not using it); installed with them switched on")
    for e in missing(optional):
        report("ok", f"optional, not installed: {e['id']}: {e['what']}" + (f" (`{command([e], dist)}`)" if command([e], dist) else ""))
    for e, here, want in behind_recipe(dist, set(e["id"] for e in data["deps"]) - set(skip)):
        report("WARN", f"{e['id']} {here} here, the recipe builds {want}: build it again when you can (the steps below)")
        print("\n".join(recipe(e, data["sources"], dist)))
    old = outdated(set(e["id"] for e in data["deps"]) - set(skip))
    for e, v in old:
        report("WARN" if installing else "FAIL", f"too old on {name}: {e['id']} {v} here, Drift needs {e['minVersion']['min']} or newer; build the newer one (`drift deps --build {e['id']}` runs the steps):")
        print("\n".join(recipe(e, data["sources"], dist)))
    if not miss:
        if not old:
            report("ok", f"every program Drift needs here is installed ({name})")
        return 1 if old else 0
    pkg, hand = split(miss, dist)
    cmd = command(miss, dist)
    for e in miss:
        by_package = cmd and e in pkg
        # --install answers for the packages; what has to be built stays a WARN there.
        report("WARN" if installing else "FAIL", f"missing on {name}: {e['id']}: {e['what']}; without it: {e['without']}"
               + (" (installing it now)" if installing and by_package else ""))
    code = 0
    if cmd:
        print(f"\nInstall:\n  {cmd}")
        if installing:
            argv = install_argv(cmd)
            if argv is None:
                report("FAIL", "no terminal to ask for the password and no pkexec: run `drift deps --install` in a terminal")
                return 1
            print(f"\n$ {' '.join(argv)}", flush=True)
            code = subprocess.run(argv).returncode
            if code:
                report("FAIL", f"the install command ended with {code}")
            else:
                drop_shadowing_units()
                gone = [e for e in pkg if not present(e)]
                if len(gone) < len(pkg):
                    report("ok", "installed: " + ", ".join(e["id"] for e in pkg if e not in gone))
                for e in gone:
                    code = 1
                    report("FAIL", f"{e['id']}: {e[dist]} is installed, but its check still finds nothing (deps.json)")
    if hand:
        print("\nNot in the package manager: build each one with `drift deps --build <id>` (it shows the steps and asks first) or by hand:")
        for e in hand:
            print("\n".join(recipe(e, data["sources"], dist)))
    if not installing and cmd:
        print("\n`drift deps --install` runs the install command.")
    return 1 if code or hand or (cmd and not installing) or old else 0


def buildable(e, dist, run_version=None):
    """Why entry e is not built here, or None: it needs a source, and where the distro has a package
    only one older than its `minVersion` is built. An AUR one on Arch needs a source whose steps
    work there (`arch`), else only an AUR helper builds it."""
    if not e.get("source"):
        return f"{e['id']} has no recipe in deps.json"
    if dist == "arch" and e.get("aur"):
        return None if load()["sources"][e["source"]].get("arch") else f"{e['id']} is in the AUR: yay -S {e['arch']}"
    if dist and e.get(dist) and not too_old(e, run_version):
        return f"{e['id']} has a package here: `drift deps --install`"
    return None


def build_script(source, tmp):
    """The recipe as one bash script: stops at the first failing step; before each step a marker line
    (`drift-step <n>`) that names the step a failure stopped at."""
    lines = ["set -e -o pipefail", f"tmp={json.dumps(str(tmp))}", "export tmp"]
    for i, step in enumerate(source["steps"]):
        lines += [f"echo 'drift-step {i + 1}'", pinned(source, step)]
    return "\n".join(lines) + "\n"


def run_build(source, tmp, out=None):
    """Runs the recipe in bash, its output passed through. (exit code, the step it stopped at or 0,
    its last 40 lines)."""
    out = out or sys.stdout
    tail = collections.deque(maxlen=40)
    step = 0
    with subprocess.Popen(["bash", "-c", build_script(source, tmp)], stdout=subprocess.PIPE,
                          stderr=subprocess.STDOUT, text=True, errors="replace") as proc:
        for line in proc.stdout:
            m = re.fullmatch(r"drift-step (\d+)\n?", line)
            if m:
                step = int(m.group(1))
                print(f"\n$ {pinned(source, source['steps'][step - 1])}", file=out, flush=True)
                continue
            tail.append(line.rstrip("\n"))
            print(line, end="", file=out, flush=True)
        code = proc.wait()
    return code, step if code else 0, list(tail)


def build_cmd(dep_id, yes=False, dry_run=False, ask=input, tty=None, run_version=None):
    """`drift deps --build <id>`: the recipe with its pin filled in, one question, then the steps in a
    build folder of Drift's own ($XDG_CACHE_HOME/drift/build/<id>, gone afterwards), and the version
    it built against the pin. In a sandbox (DRIFT_HOME) it only prints."""
    data = load()
    e = next((x for x in data["deps"] if x["id"] == dep_id), None)
    if e is None:
        report("FAIL", f"{dep_id}: not in deps.json (`drift deps --json` lists them)")
        return 2
    dist, _ = distro()
    why = buildable(e, dist, run_version)
    if why:
        report("FAIL", why)
        return 1
    s = data["sources"][e["source"]]
    print("\n".join(recipe(e, data["sources"], dist)[:1] + [l for l in recipe(e, data["sources"], dist)[1:] if "mktemp" not in l]))
    tmp = DRIFT_CACHE / "build" / dep_id
    print(f"    (in {tmp}, removed afterwards; the steps' own sudo asks for your password)")
    if dry_run or not LIVE:
        report("ok", "dry run: nothing ran" if dry_run else "a sandbox (DRIFT_HOME): nothing ran")
        return 0
    if not yes:
        if not (sys.stdin.isatty() if tty is None else tty):
            report("FAIL", "no terminal to ask: `drift deps --build " + dep_id + " --yes` runs it without the question")
            return 1
        if ask(f"\nBuild {dep_id} with these steps? [y/N] ").strip().lower() not in ("y", "yes"):
            report("ok", "nothing ran")
            return 1
    shutil.rmtree(tmp, ignore_errors=True)
    tmp.mkdir(parents=True)
    try:
        code, step, tail = run_build(s, tmp)
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
    if tmp.exists():
        report("WARN", f"{tmp} is left (files the steps' sudo made); remove it with sudo rm -r")
    if code:
        report("FAIL", f"{dep_id}: step {step} of {len(s['steps'])} ended with {code}: {pinned(s, s['steps'][step - 1]) if step else '(before the first step)'}")
        print("\n".join("    " + l for l in tail))
        return 1
    want = s.get("version")
    if want and e.get("minVersion"):
        found = found_version(e, run_version)
        if not found or found < version_of(want):
            report("FAIL", f"{dep_id}: built, but `{' '.join(e['minVersion']['argv'])}` says {'.'.join(map(str, found)) if found else 'no version'}, the recipe pins {want} (another one first on PATH?)")
            return 1
        report("ok", f"{dep_id} {'.'.join(map(str, found))} installed (the recipe pins {want})")
        return 0
    if not present(e):
        report("FAIL", f"{dep_id}: the steps ran, but its check still finds nothing")
        return 1
    report("ok", f"{dep_id} installed" + (f" (pinned {s.get('commit', '')[:7]})" if s.get("commit") else ""))
    return 0
