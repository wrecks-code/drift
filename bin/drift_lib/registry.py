"""The parts (parts/<id>/part.json) and what follows from them: each part's files, install
links, defaults."""
import json
import os
import re
import sys
from pathlib import Path

from .common import load_json
from .paths import HOME, KINDS, home_path, KIT, OFF_FILE, PARTS, REPO, STATE_FILES


def system_unit(name):
    """The distro's own user unit `name`, if it ships one (DRIFT_SYSTEM_UNITS: colon-separated dirs, for tests)."""
    dirs = os.environ.get("DRIFT_SYSTEM_UNITS")
    # systemd's own user unit dirs (systemd.unit(5)): the distro's, the admin's, a build from source's.
    dirs = dirs.split(":") if dirs is not None else ["/usr/lib/systemd/user", "/etc/systemd/user", "/usr/local/lib/systemd/user"]
    return any((Path(d) / f"{name}.service").is_file() for d in dirs if d)


def unit_text(service):
    """The text of Drift's unit file for `service` (systemd/, as `drift install` links it); "" if it has none."""
    try:
        return (REPO / "systemd" / f"{service}.service").read_text()
    except OSError:
        return ""


def off_by_condition(text, home=HOME):
    """A `ConditionPathExists=` of the unit does not hold now: the unit is off by a setting (Game
    Streaming's ~/.config/drift/streaming-on, written by `drift apply`), not failed."""
    for line in text.splitlines():
        if line.startswith("ConditionPathExists="):
            want = line.split("=", 1)[1].strip()
            negate = want.startswith("!")
            if Path(want.lstrip("!").replace("%h", str(home))).exists() == negate:
                return True
    return False


def runs_qs(text):
    """The unit runs Quickshell itself (`ExecStart=qs …`); else it runs a program that starts a
    Quickshell only while it shows something, with no log of a loaded config and no IPC to answer in
    between."""
    start = next((l.split("=", 1)[1].split() for l in text.splitlines() if l.startswith("ExecStart=")), [])
    return not start or Path(start[0].lstrip("-@+!")).name in ("qs", "quickshell")


def registry():
    """{"core": the core part, "parts": every other part, by kind and id}; each part is its
    part.json plus `id`, the folder's name."""
    core, parts = None, []
    for f in sorted(PARTS.glob("*/part.json")):
        p, err = load_json(f)
        if p is None:
            print(f"FAIL  {f.relative_to(REPO)}: {err}")
            sys.exit(1)
        p = dict(p, id=f.parent.name)
        if p.get("kind") == "core":
            core = p
        else:
            parts.append(p)
    if core is None:
        print("FAIL  parts/: no part of kind core")
        sys.exit(1)
    rank = {k: i for i, k in enumerate(KINDS)}
    return {"core": core, "parts": sorted(parts, key=lambda p: (rank.get(p.get("kind"), len(rank)), p["id"]))}


def all_parts(reg):
    return [reg["core"]] + reg["parts"]


def page_of(p):
    """parts/<id>/Settings.qml for a part with settings (a `store`), else None."""
    return PARTS / p["id"] / "Settings.qml" if p.get("store") else None


def defaults_of(p):
    return PARTS / p["id"] / "defaults.js"


def kind_by_rule(p):
    """What a part that is no widget, surface or core is: a `page` when its settings page is
    all it has (a store, no service, unit or Quickshell config of its own), else a `tool` (it runs
    something of its own, or has nothing to show)."""
    return "page" if p.get("store") and not (p.get("service") or p.get("units") or p.get("qs")) else "tool"


def host_of(reg, p):
    """The surface part a page's settings are read by; None for other kinds."""
    return next((h for h in all_parts(reg) if p.get("host") and h["id"] == p["host"] and h["kind"] == "surface"), None)


def repo_paths(p):
    """Repo paths a part owns; directories end with '/'."""
    out = [f"parts/{p['id']}/"]
    if p["kind"] == "core":
        out += ["kit/", "bin/drift"]
    if p.get("qs"):
        out.append(f"surfaces/{p['qs']}/")
    if p.get("service"):
        out.append(f"systemd/{p['service']}.service")
    return out + [f"systemd/{u}.service" for u in p.get("fallbackUnits", [])] + list(p.get("files", {}))


AGENT_SKILLS = (".claude/skills", ".codex/skills", ".agents/skills")


def install_map(p):
    """{path under $HOME: repo path} — the links `install` creates for a part."""
    out = {}
    if p["kind"] == "core":
        out[".local/bin/drift"] = "bin/drift"
        # The skill for coding agents, where an agent looks for the user's skills: only a
        # folder that is there already (no agent installed, nothing created).
        for d in AGENT_SKILLS:
            if home_path(d).is_dir():
                out[f"{d}/drift"] = "skills/drift"
    if p.get("qs"):
        out[f".config/quickshell/{p['qs']}"] = f"surfaces/{p['qs']}"
    if p.get("service"):
        out[f".config/systemd/user/{p['service']}.service"] = f"systemd/{p['service']}.service"
    for src, dst in p.get("files", {}).items():
        out[dst] = src
    # A program only this part needs lives in its folder and is named in `helpers`: on the PATH as
    # ~/.local/bin/<name>, like the shared ones of bin/.
    for h in own_helpers(p):
        out[f".local/bin/{h}"] = f"parts/{p['id']}/{h}"
    # A unit Drift ships for a program whose package may not: linked only while the distro has none.
    for u in p.get("fallbackUnits", []):
        if not system_unit(u):
            out[f".config/systemd/user/{u}.service"] = f"systemd/{u}.service"
    return out


def own_helpers(p):
    """The `helpers` of a part that are programs in its own folder (parts/<id>/<name>); the others
    are shared ones of bin/ or the system's."""
    return [h for h in p.get("helpers", []) if "/" not in h and (PARTS / p["id"] / h).is_file()]


def linked(home_rel, repo_rel):
    link = home_path(home_rel)
    return link.is_symlink() and link.resolve() == (REPO / repo_rel).resolve()


def installed(p, reg=None):
    """A part counts as installed here if any of its install paths exists (`--parts` installs some).
    One with nothing to link (a settings page, a tool) goes with its host, else with the core."""
    links = install_map(p)
    if not links and reg is not None and p["kind"] != "core":
        return installed(host_of(reg, p) or reg["core"], reg)
    return any(home_path(h).exists() or home_path(h).is_symlink() for h in links)


def installed_parts(reg):
    return [p for p in all_parts(reg) if installed(p, reg)]


def off_ids():
    """Part ids switched off on this machine (~/.config/drift/off; `#` starts a comment)."""
    try:
        lines = OFF_FILE.read_text().splitlines()
    except OSError:
        return []
    return [s for s in (l.split("#", 1)[0].strip() for l in lines) if s]


def needs_here(p, store):
    """A part's `needs` count here: its `needsWhen` ({setting: value}) all hold in its settings
    (`store`: the settings store; its defaults.js where unset). No `needsWhen`: always."""
    when = p.get("needsWhen")
    if not when:
        return True
    group = (store or {}).get(p.get("store")) if isinstance(store, dict) else None
    conf = {**((read_defaults(defaults_of(p))[0] or {}) if p.get("store") else {}), **(group if isinstance(group, dict) else {})}
    return all(conf.get(k) == v for k, v in when.items())


def active_parts(reg):
    """Installed and not switched off: what should run here."""
    off = set(off_ids())
    return [p for p in installed_parts(reg) if p["id"] not in off]


def part_files(p, exts=(".qml", ".js", ".json", ".py", "")):
    """Every real file of a part in the repo: links and runtime state left out."""
    out = []
    for r in repo_paths(p):
        base = REPO / r.rstrip("/")
        if base.is_file():
            if not base.is_symlink() and base.suffix in exts:
                out.append(base)
            continue
        for dirpath, dirnames, filenames in os.walk(base):
            dirnames[:] = sorted(d for d in dirnames if not os.path.islink(os.path.join(dirpath, d)))
            for name in sorted(filenames):
                f = Path(dirpath) / name
                if not f.is_symlink() and name not in STATE_FILES and f.suffix in exts:
                    out.append(f)
    return out


def read_defaults(path):
    """defaults.js -> dict. Format (enforced): one `key: <JSON value>,` per line."""
    try:
        text = path.read_text()
    except OSError as e:
        return None, str(e)
    m = re.search(r"^var defaults = \{\n(.*?)\n?\};", text, re.S | re.M)
    if not m:
        return None, "no `var defaults = { … };` block"
    out = {}
    for line in m.group(1).splitlines():
        s = line.strip()
        if not s or s.startswith("//"):
            continue
        mm = re.match(r"^(\w+):\s*(.+?),?$", s)
        if not mm:
            return None, f"line {s!r} isn't `key: value,`"
        try:
            out[mm.group(1)] = json.loads(mm.group(2))
        except ValueError:
            return None, f"{mm.group(1)}: {mm.group(2)} isn't a JSON value"
    return out, None


def kit_files(dirs=None):
    """Kit files in subfolders (all of them, or only `dirs`), at any depth."""
    return sorted(f for f in KIT.rglob("*") if f.parent != KIT and f.suffix in (".qml", ".js") and f.is_file()
                  and (dirs is None or f.relative_to(KIT).parts[0] in dirs))


def qml_folders():
    """Every folder under kit/ and parts/ with QML types in it (not the links inside the repo)."""
    out = set()
    for top in (KIT, PARTS):
        for f in top.rglob("*.qml"):
            if f.name[0].isupper() and not any(x.is_symlink() for x in f.relative_to(REPO).parents if x != Path(".")):
                out.add(f.parent)
    return sorted(out)


def folder_qmldir(folder):
    """The qmldir a folder of kit/ or parts/ needs: what Quickshell writes for a folder it finds at
    start (`module qs.<path>`, every QML type, `singleton` for a pragma Singleton). A part's widget
    or page is loaded later, through Quickshell's qs:@/qs/ URLs, and those can't list a folder:
    without the file its types are not found, and a file:// URL instead gives it its own copy of
    every singleton. "" for a folder without QML types."""
    folder = Path(folder)
    lines = []
    for f in sorted(folder.glob("*.qml")):
        if not f.name[0].isupper():
            continue
        head = f.read_text(errors="ignore").split("{", 1)[0]
        single = re.search(r"^\s*pragma Singleton\s*$", head, re.M)
        lines.append(("singleton " if single else "") + f"{f.stem} 1.0 {f.name}")
    if not lines:
        return ""
    module = "qs." + ".".join(folder.resolve().relative_to(REPO.resolve()).parts)
    return "".join(l + "\n" for l in [f"module {module}"] + lines)
