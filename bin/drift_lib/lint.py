"""`drift lint`: static checks on the repo, no live system needed."""
import functools
import json
import os
import re
import shlex
import shutil
import subprocess
import tempfile
from pathlib import Path

from . import common, deps, schema
from .common import load_json, rel, report, run
from .deny import lint_deny_words
from .docs import docs_problems
from .lint_docs import lint_doc_pages
from .lint_helpers import lint_helpers
from .lint_ipc import lint_ipc
from .lint_network import lint_network
from .lint_notice import lint_notice
from .lint_programs import lint_programs
from .lint_surfaces import lint_surfaces
from .paths import EXAMPLES, TEMPLATES, DEVDOC, KINDS, KIT, PARTS, REPO, SURFACES, SYSTEMD, TESTS
from .registry import all_parts, defaults_of, host_of, kind_by_rule, install_map, page_of, folder_qmldir, part_files, qml_folders, read_defaults, registry, repo_paths
from .settings import declared_migrations, migration_problems, part_keys, migration_shape

# What a part.json may say (docs/PARTS.md).

# The bar widget contract (docs/WIDGETS.md): what a part.json may excuse, each with a reason.
# `secondary` only for a while ("until #<issue>"): the slot no longer calls it.
WIDGET_EXCEPTIONS = {
    "popout": "has no popout",
    "activate": "runs activate() on a left click",
    "secondary": "declares secondary()",
    "rightButton": "takes the right button in its own mouse area",
    "middleButton": "takes the middle button in its own mouse area (quickAction() is the way)",
    "clock": "sets `clock: true` on a BarText (the bold of drift · Time)",
}


@functools.lru_cache(maxsize=None)
def git_listing():
    """The repo's tracked and untracked, not ignored files (git ls-files), asked once per run; None
    without git (a copy without .git)."""
    try:
        out = subprocess.run(["git", "-C", str(REPO), "ls-files", "-co", "--exclude-standard", "-z"],
                             capture_output=True, check=True).stdout.decode().split("\0")
    except (OSError, subprocess.CalledProcessError):
        return None
    return tuple(REPO / n for n in out if n)


@functools.lru_cache(maxsize=None)
def _read_text(path, errors, mtime, size):
    return Path(path).read_text(errors=errors)


def read_text(path, errors=None):
    """A file's text, read once per run while it stays as it is: every rule reads the same few
    hundred files; one written again (a test's) is read again."""
    st = os.stat(path)
    return _read_text(path, errors, st.st_mtime_ns, st.st_size)


@functools.lru_cache(maxsize=None)
def listing(repo):
    """(path, its text) of every file and link of the repo, sorted, asked once per run: about a hundred
    rules ask for the files below some folder."""
    found = git_listing()
    if found is None:
        found = []
        for root, dirs, files in os.walk(repo):
            r = Path(root)
            dirs[:] = [d for d in dirs if d != ".git" and not (r / d / ".git").exists() and r / d != repo / WORKTREE]
            found += [r / f for f in files]
            found += [r / d for d in dirs if (r / d).is_symlink()]
    return tuple((f, str(f)) for f in sorted(found))


def repo_files(under=None):
    """The files and links of this repo below `under`: tracked ones plus untracked ones git does not ignore.
    Never walks into the issue-lane worktree folder, another git worktree or any ignored folder. In a copy without
    .git (the clean-copy test run) it walks the folders and skips `.git`, WORKTREE and any folder
    that has a `.git` of its own."""
    under = str(Path(under or REPO))
    return [f for f, name in listing(REPO) if (name == under or name.startswith(under + "/")) and (f.is_symlink() or f.is_file())]


def settings_groups():
    """The settings app's side list groups, in order: `groupMeaning` in surfaces/settings/nav.js."""
    text = read_text((SURFACES / "settings/nav.js"))
    m = re.search(r"^var groupMeaning = \{(.*?)^\};", text, re.M | re.S)
    return re.findall(r'^\s*"([^"]+)":', m.group(1), re.M) if m else []


WHAT_TECHNICAL = re.compile(r"~/|`|\.(lua|json|conf|service|py|qml)\b|\bdrift[- ]\w|settings id|hypr/")
WHAT_MAX = 130


def lint_registry(reg):
    before = common.fails
    # Keys and the types of their values: schemas/part.schema.json.
    part_schema = schema.load("part")
    seen = {"id": set(), "store": set(), "service": set()}
    for p in all_parts(reg):
        where = f"parts/{p['id']}/part.json"
        for key, ids in seen.items():
            v = p.get(key)
            if v and v in ids:
                report("FAIL", f"{where}: {key} {v!r} used by another part too")
            if v:
                ids.add(v)
        shape = schema.problems({k: v for k, v in p.items() if k != "id"}, part_schema)
        if shape:
            report("FAIL", f"{where} (schemas/part.schema.json): " + "; ".join(shape))
            continue
        # `what` is the line under a page's switch and in the search: for the user, no paths,
        # programs or setting ids; those go in `doc`, the docs table's text.
        if WHAT_TECHNICAL.search(p.get("what", "")) or len(p.get("what", "")) > WHAT_MAX:
            report("FAIL", f"{where}: `what` is read by the user (one plain line, at most {WHAT_MAX} characters, no paths, "
                           "units or commands); the docs table's text goes in `doc`")
        if p.get("links") and p["kind"] != "core":
            report("FAIL", f"{where}: links are the core's; a surface gets kit and parts by itself")
        if p["kind"] == "surface" and not (p.get("qs") and p.get("service")):
            report("FAIL", f"{where}: a surface needs qs and service")
        # A page is only a settings page; a tool runs something of its own (kind_by_rule).
        if p["kind"] in ("page", "tool") and p["kind"] != kind_by_rule(p):
            report("FAIL", f"{where}: kind `{p['kind']}`, but by what it has it is a `{kind_by_rule(p)}` (a page has a store and "
                           "no service, unit or qs of its own; anything else is a tool)")
        if p.get("host") and not host_of(reg, p):
            report("FAIL", f"{where}: host is the id of a surface part, the one that reads the page's settings")
        if p["kind"] == "widget" and not p.get("store"):
            report("FAIL", f"{where}: a widget needs store")
        if p["kind"] == "widget" and not (PARTS / p["id"] / "Widget.qml").is_file():
            report("FAIL", f"parts/{p['id']}: a widget part draws in the Drift bar from Widget.qml (docs/WIDGETS.md)")
        if p.get("store") and not p.get("icon"):
            report("FAIL", f"{where}: a part with a settings page needs an icon (Material Symbols name)")
        # Its place in the side list: a group of surfaces/settings/nav.js; a bar widget without
        group = p.get("group")
        # one sits under the Bar, a part shown on another's page (`pageOn`) has no line there.
        if p.get("pageOn"):
            on = next((q for q in all_parts(reg) if q.get("store") == p["pageOn"]), None)
            if not p.get("store") or not on or on is p or on.get("pageOn") or not on.get("group") or group or p.get("pageAfter") or p.get("pageName"):
                report("FAIL", f"{where}: `pageOn` names another part with a page in the side list; the part itself then has no "
                               "`group`, `pageAfter` or `pageName` (docs/STANDARDS-SETTINGS.md → The side list)")
        elif p.get("store") and (group or p["kind"] != "widget") and group not in settings_groups():
            report("FAIL", f"{where}: group {group!r} is none of the settings groups " + ", ".join(settings_groups())
                           + " (docs/STANDARDS-SETTINGS.md → The side list)")
        # Switched on and off by its service (`drift parts off`); the note says what stops working.
        if p.get("optional") and not (p.get("service") and not p.get("onDemand") and p.get("offNote")):
            report("FAIL", f"{where}: an optional part needs a service (not on demand) and an offNote")
        unit = SYSTEMD / f"{p.get('service')}.service"
        # Mesa keeps a closed window's buffers cached while nothing draws; the bar draws all the time.
        if p.get("qs") and p["id"] != "bar" and unit.is_file() and "Environment=bo_reuse=0" not in read_text(unit):
            report("FAIL", f"systemd/{unit.name}: a Quickshell surface needs Environment=bo_reuse=0 (docs/MEMORY.md)")
        missing = [r for r in repo_paths(p) if not (REPO / r.rstrip("/")).exists()]
        if missing:
            report("FAIL", f"{p['id']}: missing in the repo: " + ", ".join(missing))
    # git takes a part's files away and leaves Python's caches behind, and with them the folder.
    def folders(root):
        return [d for d in sorted(root.glob("*")) if d.is_dir() and [f.name for f in d.iterdir()] != ["__pycache__"]]
    for d in folders(PARTS):
        if not (d / "part.json").is_file():
            report("FAIL", f"parts/{d.name} has no part.json (`drift new` makes new parts)")
    for d in folders(SURFACES):
        if d.name not in {p.get("qs") for p in all_parts(reg)}:
            report("FAIL", f"surfaces/{d.name} is no part's surface (part.json `qs`)")
    for u in sorted(SYSTEMD.glob("*.service")):
        if u.stem not in seen["service"] and not any(f"systemd/{u.name}" in p.get("files", {}) or u.stem in p.get("fallbackUnits", []) for p in all_parts(reg)):
            report("FAIL", f"systemd/{u.name} belongs to no part (service, files or fallbackUnits)")
    linked = {home for p in all_parts(reg) for home in install_map(p)}
    for u in sorted(SYSTEMD.glob("*.service")):
        unit_problem(u)
        unlinked_program_problem(u, linked)
        icon_theme_problem(u)
        quickshell_unit_problem(u)
        shared_shape_problem(u)
    if common.fails == before:
        report("ok", f"parts: {len(all_parts(reg))} part.json files, every part complete in the repo")


ICON_THEME = "Environment=QS_ICON_THEME=Papirus-Dark"


def icon_theme_problem(unit):
    """One icon theme for every Quickshell unit: the same app gets the same icon in the dock and
    in a notification. A unit that starts qs sets it, and to the one value (deps.json: papirus-icon-theme)."""
    lines = [l.strip() for l in read_text(unit).splitlines() if not l.lstrip().startswith("#")]
    if any(re.match(r"ExecStart=[-@:+!]*(\S*/)?qs\s", l) for l in lines) and ICON_THEME not in lines:
        report("FAIL", f"systemd/{unit.name}: a Quickshell unit needs {ICON_THEME}, as every other one has it")


def quickshell_unit_problem(unit):
    """A Quickshell unit names qs without a path (the place differs per distribution)
    and, when it restarts, has the start limit, drift-failed@ and RestartMode=direct."""
    lines = [l.strip() for l in read_text(unit).splitlines() if not l.lstrip().startswith("#")]
    if any(re.match(r"ExecStart=[-@:+!]*\S*/qs\s", l) for l in lines):
        report("FAIL", f"systemd/{unit.name}: name qs without a path (ExecStart=qs -c <name>); the place differs per distribution")
    if "Restart=no" in lines or not any(re.match(r"ExecStart=[-@:+!]*(\S*/)?qs\s", l) for l in lines):
        return  # not Quickshell, or on demand (drift-settings): nothing restarts it, so no crash loop to limit
    for need in ("StartLimitIntervalSec=60", "StartLimitBurst=5", "OnFailure=drift-failed@%n.service", "RestartMode=direct"):
        if need not in lines:
            report("FAIL", f"systemd/{unit.name}: a Quickshell unit needs {need}, as every other one has it")


# The environment every Quickshell unit sets: the one icon theme and Mesa's buffer cache off.
QS_ENVIRONMENT = {"QS_ICON_THEME", "bo_reuse"}
# Instances of a template are started by others; drift-failed@ is the failure notice itself.
UNIT_TEMPLATES = {"drift-failed@.service"}


def shared_shape_problem(unit):
    """Every Drift unit has the shape the others have: Slice=session.slice (the desktop's own
    processes, not app.slice where systemd-oomd ends the shell for an app's memory), the Hyprland condition
    for a unit of the session, and the MemoryTHP= drop-in for a Quickshell unit (docs/MEMORY.md).
    Also: OnFailure=drift-failed@%n.service (a failure shows), Restart=on-failure for one
    that runs on (not Type=oneshot), and a Quickshell unit's Environment= set is QS_ICON_THEME and
    bo_reuse; a variable more or less is named in `# differs: Environment: <VAR>[, <VAR>]: <reason>`.
    One that differs says why in a comment line `# differs: <Key>: <reason>` that lint reads."""
    text = read_text(unit)
    lines = [l.strip() for l in text.splitlines() if not l.lstrip().startswith("#")]
    differs = {m.group(1) for m in re.finditer(r"^# differs: (\w+): \S", text, re.M)}
    if "Slice=session.slice" not in lines and "Slice" not in differs:
        report("FAIL", f"systemd/{unit.name}: needs Slice=session.slice (or a comment `# differs: Slice: <reason>`)")
    if "WantedBy=drift-session.target" in lines and "ConditionEnvironment=HYPRLAND_INSTANCE_SIGNATURE" not in lines \
            and "ConditionEnvironment" not in differs:
        report("FAIL", f"systemd/{unit.name}: a unit of the session needs ConditionEnvironment=HYPRLAND_INSTANCE_SIGNATURE "
                       "(or a comment `# differs: ConditionEnvironment: <reason>`)")
    is_qs = any(re.match(r"ExecStart=[-@:+!]*(\S*/)?qs\s", l) for l in lines)
    if unit.name not in UNIT_TEMPLATES:
        if "OnFailure=drift-failed@%n.service" not in lines and "OnFailure" not in differs:
            report("FAIL", f"systemd/{unit.name}: needs OnFailure=drift-failed@%n.service, so a failure shows "
                           "(or a comment `# differs: OnFailure: <reason>`)")
        if "Type=oneshot" not in lines and "Restart=on-failure" not in lines and "Restart" not in differs:
            report("FAIL", f"systemd/{unit.name}: needs Restart=on-failure as the others have it "
                           "(or a comment `# differs: Restart: <reason>`)")
    if is_qs:
        env = {v.split("=", 1)[0] for l in lines if l.startswith("Environment=") for v in l[len("Environment="):].split()}
        named = {w for m in re.finditer(r"^# differs: Environment: ([^:]+):\s*\S", text, re.M) for w in re.findall(r"\w+", m.group(1))}
        for var in sorted((env ^ QS_ENVIRONMENT) - named):
            report("FAIL", f"systemd/{unit.name}: Environment={var} is {'set here only' if var in env else 'missing here'}; "
                           f"a Quickshell unit sets {', '.join(sorted(QS_ENVIRONMENT))} (or a comment "
                           f"`# differs: Environment: {var}: <reason>`)")
    if is_qs and "MemoryTHP" not in differs and not (SYSTEMD / f"{unit.stem}.service.d/memory-thp.conf").is_file():
        report("FAIL", f"systemd/{unit.name}: a Quickshell unit needs systemd/{unit.stem}.service.d/memory-thp.conf "
                       "(copy it from another unit)")


def unit_problem(unit):
    """A Drift unit starts and stops with drift-session.target: PartOf= it, and WantedBy= it
    when it can be enabled. Never graphical-session.target, which every desktop starts (GNOME too)."""
    lines = {l.strip() for l in read_text(unit).splitlines() if not l.lstrip().startswith("#")}
    keys = ("PartOf=", "WantedBy=", "RequiredBy=", "After=", "Requires=", "Wants=", "BindsTo=")
    if any(l.startswith(keys) and "graphical-session.target" in l for l in lines):
        report("FAIL", f"systemd/{unit.name}: a Drift unit hangs on drift-session.target, never on graphical-session.target (a GNOME login starts that too)")
    elif "PartOf=drift-session.target" not in lines or ("[Install]" in lines and "WantedBy=drift-session.target" not in lines):
        report("FAIL", f"systemd/{unit.name}: a unit of the Drift session needs PartOf= and (to be enabled) WantedBy=drift-session.target")


def unlinked_program_problem(unit, linked):
    """A unit that runs %h/.local/bin/<name> needs `drift install` to put it there: a part's
    `helpers` (parts/<id>/<name>) or `files` (bin/<name>) links it. Without, the unit never starts."""
    for n, line in enumerate(read_text(unit).splitlines(), 1):
        if line.lstrip().startswith("#"):
            continue
        for name in re.findall(r"%h/\.local/bin/([\w.-]+)", line):
            if f".local/bin/{name}" not in linked:
                report("FAIL", f"systemd/{unit.name}:{n}: runs ~/.local/bin/{name}, which no part links there "
                               f"(name it in the part's `helpers` when it is parts/<id>/{name}, or in `files` when it is bin/{name})")


# A list written as text, "a,b" or "a, b(c)": words joined by commas. Text that only holds a
# comma (a date pattern, a sentence) has more than words in it.
COMMA_LIST = re.compile(r"^\s*[\w.()+:-]+(\s*,\s*[\w.()+:-]+)+\s*$")


def lint_settings(reg):
    """One defaults.js per settings page; widget, page and surface all read through it."""
    before = common.fails
    n = 0
    everywhere = everywhere_code()
    for p in all_parts(reg):
        pid = p.get("store")
        if not pid:
            continue
        d = PARTS / p["id"]
        n += 1
        defaults, err = read_defaults(defaults_of(p))
        if defaults is None:
            report("FAIL", f"parts/{p['id']}/defaults.js: {err}")
            continue
        for k, v in defaults.items():
            if isinstance(v, str) and COMMA_LIST.match(v):
                report("FAIL", f"parts/{p['id']}/defaults.js: {k} is a list written as comma text: a list is an array, [\"a\", \"b\"]")
        page_path = page_of(p)
        page = read_text(page_path) if page_path.is_file() else ""
        if not page:
            report("FAIL", f"parts/{p['id']}: a part with a store needs Settings.qml")
        if "defaults: D.defaults" not in page or 'import "defaults.js" as D' not in page:
            report("FAIL", f"parts/{p['id']}/Settings.qml must take `defaults: D.defaults` from defaults.js")
        if f'    store: "{pid}"' not in page:
            report("FAIL", f"parts/{p['id']}/Settings.qml: `store` isn't the store id {pid!r} (copy-paste?)")
        if (d / "apply.py").is_file() and "DriftApply" not in page:
            report("FAIL", f"parts/{p['id']}/Settings.qml: the part has an apply.py, so the page needs a DriftApply or a changed value waits for the next `drift apply`")

        # (file, text, property name, defaults it must stay within)
        readers = []
        # The part's own code gets `conf` from its host and reads the same keys.
        # A widget with "display" gets the bar's base settings merged in (kit/bar/widget.js).
        own = (defaults | read_defaults(KIT / "bar/widget.js")[0]) if p.get("display") else defaults
        for f in sorted(d.glob("*.qml")):
            if f != page_path:
                readers.append((f, read_text(f), "conf", own))
        if p["kind"] == "core":
            ws = KIT / "qs/DriftSettings.qml"
            readers.append((ws, read_text(ws), "uiConf", defaults))
        cfg = SURFACES / p["qs"] / "Config.qml" if p.get("qs") else None
        if cfg and cfg.is_file():
            c = read_text(cfg)
            readers.append((cfg, c, "conf", defaults))
            # import "parts/dock/defaults.js" -> dockConf.<key> within the dock's defaults
            for other_id in sorted(set(re.findall(r'^import "parts/(\w+)/defaults\.js"', c, re.M)) - {p["id"]}):
                other = read_defaults(PARTS / other_id / "defaults.js")[0]
                if other:
                    readers.append((cfg, c, other_id + "Conf", other))
        for path, text, name, keys in readers:
            unknown = sorted(set(re.findall(rf"\b{name}\.(\w+)", text)) - set(keys))
            if unknown:
                report("FAIL", f"{rel(path)}: reads {', '.join(unknown)}, not in defaults.js")

        host = host_of(reg, p)
        files = part_files(p) + (part_files(host) if host else [])
        corpus = "\n".join(code_only(f, read_text(f, errors="replace")) for f in files if f.name != "defaults.js" and f != page_path)
        unused = [k for k in defaults if not key_read(k, corpus) and not read_elsewhere(pid, p["id"], k, everywhere)]
        if unused:
            report("FAIL", f"{pid}: the settings page offers {', '.join(unused)}, nothing reads it")
    if common.fails == before:
        report("ok", f"settings: {n} defaults.js, pages/widgets/surfaces read through them, no unused or unknown keys")


# A comment to the end of its line, by the file's language: after a line start or a space,
# so `http://` in a string stays.
COMMENT = {".qml": r"(^|\s)//.*$", ".js": r"(^|\s)//.*$", ".mjs": r"(^|\s)//.*$", ".py": r"(^|\s)#.*$",
           ".lua": r"(^|\s)--.*$", ".sh": r"(^|\s)#.*$", "": r"(^|\s)#.*$"}


def code_only(f, text):
    """`text` without its comments (block comments of QML/JS too), for key_read."""
    if f.suffix in (".qml", ".js", ".mjs"):
        text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
    rx = COMMENT.get(f.suffix)
    return re.sub(rx, r"\1", text, flags=re.M) if rx else text


def everywhere_code():
    """Every QML and JS file of the parts, surfaces and kit without comments, for read_elsewhere."""
    return "\n".join(code_only(f, read_text(f, errors="replace")) for f in repo_files(REPO)
                     if f.suffix in (".qml", ".js") and f.is_file() and not f.is_symlink()
                     and f.relative_to(REPO).parts[0] in ("parts", "surfaces", "kit"))


def read_elsewhere(store, part_id, key, code):
    """Another part reads the key from this part's store: `store("driftSound").key` or
    the `<part>Conf.key` its surface's Config imports (`soundConf.inputSwitch` in Quick Settings)."""
    return re.search(rf'store\("{store}"\)\??\.{key}\b|\b{part_id}Conf\??\.{key}\b', code) is not None


def key_read(key, code):
    """Whether `code` reads the settings key `key` in a form that reads: a property
    (`conf.key`, `Config.conf.key`, `c.key`, Lua `s.key`) or the key as a whole string
    (`c["key"]`, `v("key")`, `key: "key"`, a list of keys). Not a word in a comment or a sentence."""
    return re.search(rf"\.{key}\b|[\"']{key}[\"']", code) is not None


def module_limit_keys(source):
    """The keys of an apply.py's `LIMITS = {…}` as written (ast, nothing run)."""
    import ast
    for node in ast.parse(source).body:
        if isinstance(node, ast.Assign) and any(isinstance(t, ast.Name) and t.id == "LIMITS" for t in node.targets) \
                and isinstance(node.value, ast.Dict):
            return [k.value for k in node.value.keys if isinstance(k, ast.Constant)]
    return []


def lint_declared(reg):
    """The keys the parts declare (part.json `settings`, declared.py): each well formed, a key
    of its defaults.js, its default inside its own range, options or pattern; and one range for a
    key: its apply.py's LIMITS does not give a second one (its `limit` says what apply takes more)."""
    from .declared import consumer_repeats, declaration_problems, declared, limit_of, page_repeats
    before = common.fails
    n = 0
    of_store = {p["store"]: p["settings"] for p in all_parts(reg) if p.get("store") and isinstance(p.get("settings"), dict)}
    for p in all_parts(reg):
        if "settings" not in p:
            continue
        n += len(declared(p))
        for bad in declaration_problems(p, read_defaults(defaults_of(p))[0] if p.get("store") else {}):
            report("FAIL", bad)
        module = PARTS / p["id"] / "apply.py"
        if module.is_file():
            for k in module_limit_keys(read_text(module)):
                entry = p["settings"].get(k)
                if isinstance(entry, dict) and limit_of(entry) is not None:
                    report("FAIL", f"parts/{p['id']}/apply.py: LIMITS gives {k} a second range; part.json declares it "
                                   "(a wider one apply takes: the declaration's `limit`)")
        page = PARTS / p["id"] / "Settings.qml"
        if page.is_file():
            for line, bad in page_repeats(read_text(page), p["settings"]):
                report("FAIL", f"parts/{p['id']}/Settings.qml:{line}: {bad}")
    # The surfaces read a declared key as the page offers it: no clamp or list of their own.
    for f in repo_files(PARTS) + repo_files(SURFACES) + repo_files(KIT):
        if f.suffix not in (".qml", ".js") or f.is_symlink():
            continue
        for line, bad in consumer_repeats(read_text(f), of_store):
            report("FAIL", f"{rel(f)}:{line}: {bad}")
    if common.fails == before:
        report("ok", f"declared keys: {n}, each a key of its defaults.js with its default inside, one range each")


def lint_migrations(reg):
    """The parts' key migrations (part.json `migrations`, docs/SETTINGS.md): each step
    well formed, an old key no longer read, every move ending at a key of a defaults.js, no loop."""
    before = common.fails
    n = 0
    for p in all_parts(reg):
        steps = p.get("migrations")
        if steps is None:
            continue
        where = f"parts/{p['id']}/part.json"
        if not isinstance(steps, list):
            report("FAIL", f"{where}: migrations is a list of steps")
            continue
        for i, m in enumerate(steps):
            n += 1
            bad = migration_shape(m, p)
            if bad:
                report("FAIL", f"{where}: migrations[{i}]: {bad}")
    # Drop-in widgets are the user's, not the repo's: their stores are no target.
    for bad in migration_problems(declared_migrations(reg), part_keys(reg)):
        report("FAIL", bad)
    if common.fails == before:
        report("ok", f"key migrations: {n} declared, every one ends at a key that is read")


def widget_breaks(p):
    """{exception name: where} for what a widget part does against the contract."""
    d = PARTS / p["id"]
    files = [f for f in sorted(d.glob("*.qml")) if f.name != "Settings.qml"]
    text = {f: read_text(f) for f in files}
    found = {}

    def where(pattern):
        return next((f"{rel(f)}:{t[:m.start()].count(chr(10)) + 1}" for f, t in text.items() for m in [re.search(pattern, t, re.M)] if m), None)

    if not where(r"^\s*(readonly\s+)?property\s+Component\s+popout\b"):
        found["popout"] = rel(d / "Widget.qml")
    for name in ("activate", "secondary"):
        w = where(rf"\bfunction\s+{name}\s*\(")
        if w:
            found[name] = w
    w = where(r"\bclock\s*:\s*true\b")
    if w:
        found["clock"] = w
    for name, button in (("rightButton", "RightButton"), ("middleButton", "MiddleButton")):
        w = where(rf"acceptedButtons:[^\n]*\bQt\.{button}\b")
        if w:
            found[name] = w
    return found


def lint_widgets(reg):
    """The bar widget contract: a popout on left click, the settings page on right click (the slot's,
    never the widget's), middle click through quickAction(), `display` only with a BarDetail. What
    a part does otherwise needs a reason in its part.json `exceptions`, and a reason for nothing
    is stale."""
    before = common.fails
    widgets = [p for p in reg["parts"] if p["kind"] == "widget"]
    for p in widgets:
        where = f"parts/{p['id']}/part.json"
        exc = p.get("exceptions", {})
        if not isinstance(exc, dict):
            report("FAIL", f"{where}: exceptions is an object {{name: reason}}")
            continue
        found = widget_breaks(p)
        for name, at in found.items():
            if not str(exc.get(name, "")).strip():
                report("FAIL", f"{at}: the widget {WIDGET_EXCEPTIONS[name]}; follow docs/WIDGETS.md or give the reason in {where} exceptions.{name}")
        for name, reason in exc.items():
            if name not in WIDGET_EXCEPTIONS:
                report("FAIL", f"{where}: unknown exception {name!r} ({', '.join(WIDGET_EXCEPTIONS)})")
            elif name not in found:
                report("FAIL", f"{where}: exceptions.{name} excuses nothing any more; remove it")
            elif name == "secondary" and not re.match(r"until #\d+", str(reason)):
                report("FAIL", f"{where}: exceptions.secondary only for a while (\"until #<issue>: …\"); right click is the settings page")
        uses_detail = any(re.search(r"\bBarDetail\s*\{", read_text(f)) for f in (PARTS / p["id"]).glob("*.qml"))
        if bool(p.get("display")) != uses_detail:
            report("FAIL", f"{where}: \"display\": true and a BarDetail in the widget go together (" + ("no BarDetail folds anything" if p.get("display") else "BarDetail without \"display\": true, nobody can pick the mode") + ")")
    if common.fails == before:
        n = sum(len(p.get("exceptions", {})) for p in widgets)
        report("ok", f"widget contract: {len(widgets)} bar widgets, {n} listed exceptions")


# Text and icons in a bar pill (docs/WIDGETS.md, "Text and icons in the pill"): the kit's BarText,
# BarIcon and BarDot with a `tone`, nothing styled by hand. The pill is a widget's
# Widget.qml and, when its root is a file of the same folder (DatePill), that file; a popout in
# them is a `Component { }` and is skipped, a popout in a file of its own is never read.
PILL_TEXT_TYPES = {"Text", "Label", "TextInput", "MaterialIcon"}
PILL_STYLED = re.compile(r"(color|opacity|font\.(?:weight|bold|pixelSize|family))\s*:")
PILL_FONT_GROUP = re.compile(r"(weight|bold|pixelSize|family)\s*:")
# The bar's line: a BarText, BarIcon or BarDot is as tall as the pill and centres itself in it
# (kit/bar/line.js), so every text stands on one baseline; a pill that moves one up or down, or gives
# it a height of its own, takes it off that line.
PILL_LINE_TYPES = {"BarText", "BarIcon", "BarDot"}
PILL_PLACED = re.compile(r"(y|height|implicitHeight|padding|topPadding|bottomPadding|verticalAlignment|lineHeight|lineHeightMode|"
                         r"anchors\.(?:top|bottom|baseline|verticalCenterOffset|centerIn|fill|margins|topMargin|bottomMargin|baselineOffset))\s*:")
PILL_BLOCK = re.compile(r"^(?:component\s+(\w+)\s*:\s*)?(?:(?:readonly\s+|required\s+|default\s+)*property\s+[\w<>.]+\s+\w+\s*:\s*|[\w.]+\s*:\s*)?([A-Z][\w.]*)$")


def pill_icon_or_text(kind):
    return kind in PILL_TEXT_TYPES or kind in ("BarText", "BarIcon", "BarDot", "Image", "IconImage", "Glyph") or kind.endswith("Icon")


def pill_files(folder, widget):
    """Widget.qml and the file of its root type, when that type lives in the same folder."""
    files = [widget]
    m = re.search(r"^([A-Z]\w*)\s*\{", read_text(widget, errors="ignore"), re.M)
    if m and (folder / f"{m.group(1)}.qml").is_file():
        files.append(folder / f"{m.group(1)}.qml")
    return files


def pill_text_problems(f, clock_ok=False, family=False):
    """[(line, message)] for text or icons styled by hand in a pill file. With `family` (a built-in
    widget), an icon that is not inside a FamilyIcon is a problem too: it would show in one icon
    family only."""
    src = read_text(f, errors="ignore")
    # Strings and comments out, line breaks kept.
    src = re.sub(r'"(?:[^"\\\n]|\\.)*"|\'(?:[^\'\\\n]|\\.)*\'', '""', src)
    src = re.sub(r"/\*.*?\*/", lambda m: "\n" * m.group(0).count("\n"), src, flags=re.S)
    src = re.sub(r"//[^\n]*", "", src)
    out, alias = [], {}
    # Each block: (kind, element type or None, skipped); kind: "element", "font", "other".
    stack = [("other", None, False)]
    buf, line, start = "", 1, 1

    def check(stmt, at):
        kind, typ, skip = stack[-1]
        stmt = stmt.strip()
        if skip or not stmt:
            return
        if re.match(r"clock\s*:\s*true\b", stmt) and kind == "element" and not clock_ok:
            out.append((at, "`clock: true` is the time's bold alone (drift · Time); use a `tone`"))
        if kind == "element" and pill_icon_or_text(typ):
            m = PILL_STYLED.match(stmt)
            if m:
                out.append((at, f"{m.group(1)} set on {typ} in a bar pill; {pill_use(typ)}"))
        if kind == "element" and typ in PILL_LINE_TYPES:
            m = PILL_PLACED.match(stmt)
            if m:
                out.append((at, f"{m.group(1)} set on {typ} in a bar pill: it stands on the bar's line by itself (kit/bar/line.js); place the row around it, not the text"))
        if kind == "font" and pill_icon_or_text(typ):
            m = PILL_FONT_GROUP.match(stmt)
            if m:
                out.append((at, f"font.{m.group(1)} set on {typ} in a bar pill; {pill_use(typ)}"))

    for ch in src:
        if ch == "{":
            header = buf.strip()
            check(header, start)
            kind, typ, skip = stack[-1]
            m = PILL_BLOCK.match(header)
            if m:
                t = alias.get(m.group(2), m.group(2))
                if m.group(1):
                    alias[m.group(1)] = t
                if t in PILL_TEXT_TYPES and not skip and t != "Component":
                    out.append((start, f"{t} in a bar pill; {pill_use(t)}"))
                if family and not skip and pill_icon_or_text(t) and t not in ("BarText", "BarDot", "FamilyIcon", "Image", "IconImage", "TopAppIcon") \
                        and not any(e[0] == "element" and e[1] == "FamilyIcon" for e in stack):
                    out.append((start, f"{t} outside a FamilyIcon in a bar pill: an icon comes in both families, the drawn one inside "
                                       "`FamilyIcon { materialName: … }` (docs/WIDGETS.md, \"Icons\")"))
                stack.append(("element", t, skip or t == "Component"))
            elif header == "font":
                stack.append(("font", typ, skip))
            else:
                stack.append(("other", typ, skip))
            buf, start = "", line
        elif ch == "}":
            check(buf, start)
            if len(stack) > 1:
                stack.pop()
            buf, start = "", line
        elif ch in ";\n":
            if ch == "\n":
                line += 1
            # A statement goes on while brackets or an operator leave it open.
            if ch == ";" or not re.search(r"[(\[?:,+\-*/&|=]\s*$", buf) and buf.count("(") <= buf.count(")") and buf.count("[") <= buf.count("]"):
                check(buf, start)
                buf, start = "", line
            else:
                buf += " "
        else:
            if not buf.strip():
                start = line
            buf += ch
    return out


def pill_use(kind):
    if kind in ("BarIcon", "MaterialIcon", "Image", "IconImage", "Glyph") or kind.endswith("Icon"):
        return "a pill's icon is a FamilyIcon with a `tone`: the drawn icon inside it takes `litColor: icon.litColor`, `materialName` is its Material symbol (kit/bar/FamilyIcon.qml)"
    if kind == "BarDot":
        return "BarDot is the dot as it is"
    return "use BarText (or BarIcon for an icon) with a `tone`: normal, quiet, attention (docs/WIDGETS.md)"


# A dot between groups in a pill is a BarDot, not a BarText with a dot of its own.
PILL_DOT_TEXT = re.compile(r'\bBarText\s*\{[^{}]*?\btext\s*:\s*"\s*[·•]\s*"')


def check_pill_folders(folders, widgets=None, family=()):
    """Reports the pill text problems of the Widget.qml in each folder; the number of pill files read."""
    widgets = widgets or {}
    n = 0
    for d in folders:
        if not (d / "Widget.qml").is_file():
            continue
        for f in pill_files(d, d / "Widget.qml"):
            n += 1
            for at, msg in pill_text_problems(f, clock_ok="clock" in widgets.get(d, {}).get("exceptions", {}), family=d in family):
                report("FAIL", f"{rel(f)}:{at}: {msg}")
            raw = read_text(f, errors="ignore")
            for m in PILL_DOT_TEXT.finditer(raw):
                report("FAIL", f"{rel(f)}:{raw.count(chr(10), 0, m.start()) + 1}: a BarText that is only a dot in a bar pill; use BarDot (kit/bar)")
    return n


POPOUT_BLOCK = re.compile(r"\bpopout\s*:\s*Component\s*\{")
POPOUT_TEXT = re.compile(r"(?<![\w.])((?:Bar)?Text)\s*\{")


def braced(src, start):
    """The block from the first `{` at or after `start` to its closing brace."""
    i = src.index("{", start)
    depth = 0
    for j in range(i, len(src)):
        depth += {"{": 1, "}": -1}.get(src[j], 0)
        if depth == 0:
            return src[i:j + 1]
    return src[i:]


def popout_files(folder):
    """The files of a widget's folder its popout is made of: the types its `popout: Component { }`
    in Widget.qml uses from the folder, and theirs in turn ([(path, source)]; Widget.qml's own entry
    is the popout block alone)."""
    widget = folder / "Widget.qml"
    src = read_text(widget, errors="ignore")
    m = POPOUT_BLOCK.search(src)
    if not m:
        return []
    out, todo = [(widget, braced(src, m.start()))], [braced(src, m.start())]
    seen = {widget, folder / "Settings.qml"}
    while todo:
        for name in re.findall(r"\b([A-Z]\w*)\s*\{", todo.pop()):
            f = folder / f"{name}.qml"
            if f.is_file() and f not in seen:
                seen.add(f)
                text = read_text(f, errors="ignore")
                out.append((f, text))
                todo.append(text)
    return out


def pill_templates():
    """What people copy to make a widget: the two templates and every folder of examples/widgets."""
    return [TEMPLATES / "widget", TEMPLATES / "drop-in", *sorted(d for d in EXAMPLES.iterdir() if d.is_dir())]


def lint_popout_text(reg):
    """Every text in a popout is a PopoutText with a role: a bare Text, or a pill's BarText
    restyled, fails. The popouts of the built-in widgets, the two templates and the examples."""
    before = common.fails
    folders = [PARTS / p["id"] for p in reg["parts"] if p["kind"] == "widget"] + pill_templates()
    n = 0
    for d in folders:
        if not (d / "Widget.qml").is_file():
            continue
        for f, src in popout_files(d):
            n += 1
            # Comments and strings out, line breaks kept.
            code = re.sub(r'"(?:[^"\\\n]|\\.)*"', '""', src)
            code = re.sub(r"//[^\n]*", "", code)
            full = read_text(f, errors="ignore")
            first = full.count("\n", 0, full.index(src)) + 1
            for m in POPOUT_TEXT.finditer(code):
                line = first + code.count("\n", 0, m.start())
                report("FAIL", f"{rel(f)}:{line}: a {m.group(1)} in a popout; use PopoutText with a role (title, body, quiet)")
    if common.fails == before:
        report("ok", f"popout text: {n} popout files, every text a PopoutText")


# A popout whose root cannot be one column says why inside its Component.
POPOUT_ROOT_MARK = re.compile(r"//\s*popout-root:\s*\S")
LOOK_STEP = re.compile(r"\blook\.(space|radius)\w*")


def qml_root(text):
    """The type name of a QML file's root object."""
    m = re.search(r"^([A-Z][\w.]*)\s*\{", text, re.M)
    return m.group(1) if m else None


def lint_popout_layout(reg):
    """One layout block for every popout: the root of a widget's popout is a
    PopoutColumn, or without a card a DropRows (the Component's own root, or the root of the
    folder's file it names), and no
    popout file reads the host's `look.space*` / `look.radius*` (Sizes.* instead)."""
    before = common.fails
    folders = [PARTS / p["id"] for p in reg["parts"] if p["kind"] == "widget"] + pill_templates()
    n = allowed = 0
    for d in folders:
        if not (d / "Widget.qml").is_file():
            continue
        files = popout_files(d)
        if not files:
            continue
        n += 1
        block = files[0][1]
        name = re.search(r"\{\s*(?://[^\n]*\s*)*([A-Z][\w.]*)\s*\{", block)
        root = name.group(1) if name else None
        # A type of the folder, or one of a surface or the kit the popout shows (the bell's list).
        found = [d / f"{root}.qml"] if root and (d / f"{root}.qml").is_file() else \
            sorted(p for p in SURFACES.rglob(f"{root}.qml") if not p.is_symlink()) if root else []
        if len(found) == 1:
            root = qml_root(read_text(found[0], errors="ignore"))
        if POPOUT_ROOT_MARK.search(block):
            allowed += 1
        elif root not in ("PopoutColumn", "DropRows"):
            report("FAIL", f"{rel(d / 'Widget.qml')}: the popout's root is a {root}; make it a PopoutColumn (its sections Sizes.popoutSection apart), or without a card a DropRows")
        for f, src in files:
            code = re.sub(r"//[^\n]*", "", src)
            full = read_text(f, errors="ignore")
            first = full.count("\n", 0, full.index(src)) + 1
            for m in LOOK_STEP.finditer(code):
                line = first + code.count("\n", 0, m.start())
                report("FAIL", f"{rel(f)}:{line}: {m.group(0)} in a popout; read Sizes.{m.group(0).split('.', 1)[1]}")
    if common.fails == before:
        report("ok", f"popout layout: {n} popouts, each a PopoutColumn or DropRows ({allowed} allowed, with its reason), no look.space*/look.radius*")


def lint_pill_text(reg):
    """Text and icons in every bar pill come from the kit with a tone: built-in widgets, the two
    templates and the examples. The user's drop-ins are not the repo: `drift doctor` checks them (doctor.check_drop_ins)."""
    before = common.fails
    widgets = {PARTS / p["id"]: p for p in reg["parts"] if p["kind"] == "widget"}
    folders = list(widgets) + pill_templates()
    n = check_pill_folders(folders, widgets, family=set(widgets) | {TEMPLATES / "widget"})
    if common.fails == before:
        report("ok", f"pill text: {n} pill files, text through BarText and a tone, icons through FamilyIcon")


# An exemption: `// <kind>-exempt: <why>` on the line it excuses, or alone on a comment line
# before it (it excuses the next line of code); `<kind>-exempt-file: <why>` excuses the whole file.
# One without a reason, or one whose line the rule would not flag, fails.
EXEMPT_MARK = common.EXEMPT_MARK


def exempt_marks(lines, kind):
    """{line index excused: line index of its mark}, the line of a file mark (or None) and the
    lines of marks without a reason, for one kind of exemption."""
    covers, whole, bare = {}, None, []
    for i, l in enumerate(lines):
        if "-exempt" not in l:
            continue
        for m in EXEMPT_MARK.finditer(l):
            if m.group(1) != kind:
                continue
            if not m.group(3) or not re.search(r"\w", m.group(3)):
                bare.append(i)
            if m.group(2):
                whole = i
            elif l.lstrip().startswith("//"):
                k = i + 1
                while k < len(lines) and (not lines[k].strip() or lines[k].lstrip().startswith("//")):
                    k += 1
                covers.setdefault(k, i)
            else:
                covers.setdefault(i, i)
    return covers, whole, bare


def exempt(lines, i, whole, kind="motion"):
    """True when line i is excused from the `kind` rule (its mark need not have a reason)."""
    covers, mark, _ = exempt_marks(lines, kind)
    return whole or mark is not None or i in covers


def colour_exempt(lines, i, whole):
    return exempt(lines, i, whole, "colour")


def scroll_exempt(lines, i):
    return exempt(lines, i, False, "scroll")


def report_exempt(f, lines, kind, hits):
    """Reports each hit ({line index: message or [messages]}) its exemption does not excuse, then every `kind`
    exemption that has no reason or excuses nothing."""
    covers, whole, bare = exempt_marks(lines, kind)
    used = set()
    for i in sorted(hits):
        if i in covers:
            used.add(covers[i])
        elif whole is not None:
            used.add(whole)
        else:
            for msg in [hits[i]] if isinstance(hits[i], str) else hits[i]:
                report("FAIL", f"{rel(f)}:{i + 1}: {msg}")
    for i in bare:
        report("FAIL", f"{rel(f)}:{i + 1}: `{kind}-exempt` without a reason; write `// {kind}-exempt: <why>`")
    for i in sorted(set(covers.values()) | ({whole} if whole is not None else set())):
        if i not in used:
            report("FAIL", f"{rel(f)}:{i + 1}: a `{kind}-exempt` that excuses nothing: the {kind} rule does not flag "
                           f"{'this file' if i == whole else 'its line'}; take it out")


def qml_blocks(lines):
    """For each line, the stack of the lines that opened the blocks it is in ({ … }), strings and
    comments left out; and for each line that opens a block, the line that closes it. Several rules
    ask it of the same file: kept, so read it only."""
    return blocks_of(tuple(lines))


@functools.lru_cache(maxsize=None)
def blocks_of(lines):
    stacks, ends, stack = [], {}, []
    for i, l in enumerate(lines):
        stacks.append(list(stack))
        if "{" not in l and "}" not in l:
            continue
        code = re.sub(r'"(?:[^"\\]|\\.)*"|\'(?:[^\'\\]|\\.)*\'', '""', l)
        code = re.sub(r"//.*$", "", code)
        for ch in code:
            if ch == "{":
                stack.append(i)
            elif ch == "}" and stack:
                ends[stack.pop()] = i
    for k in stack:
        ends[k] = len(lines) - 1
    return stacks, ends


ASKS_REDUCED = re.compile(r"\breduced\(|\breduceMotion\b")


# A declared animation. One timed by M.microMs(cfg) is already a short fade ("Reduce motion" makes
# every style Fade); any other needs its file to ask M.reduced(cfg) and skip or shorten it. A
# Behavior that moves or sizes something (MOVING) is no fade: it takes M.moveMs(cfg), 0 when
# reduced.
ANIMATION = re.compile(r"\s*(?:\w+\.)?(?:Number|Property|Color|Rotation|Sequential|Parallel|Smoothed|Spring|Vector3d|Pause|Script)?Animation\b[^{]*\{|\s*(?:Number|Property|Color|Rotation|Sequential|Parallel|Smoothed|Spring)Animation on \w+")


MOVING = re.compile(r"\s*Behavior on (x|y|width|height|implicitWidth|implicitHeight|rotation|scale|zoom|zf)\s*\{")
MOVING_PROPS = {"x", "y", "width", "height", "implicitWidth", "implicitHeight", "rotation", "scale", "zoom", "zf"}
ANIMATED_PROPS = re.compile(r"\bpropert(?:y|ies)\s*:\s*\"([^\"]*)\"")


def strip_motion_calls(expr):
    """The expression without the arguments of each motion.js call (`M.ms(cfg, 200)` names a base
    the token scales) and without a comment."""
    expr = re.sub(r"//.*$", "", expr)
    out, i = "", 0
    for m in re.finditer(r"\bM\.\w+\(", expr):
        if m.start() < i:
            continue
        out += expr[i:m.end()]
        depth, j = 1, m.end()
        while j < len(expr) and depth:
            depth += {"(": 1, ")": -1}.get(expr[j], 0)
            j += 1
        out += ")"
        i = j
    return out + expr[i:]


def motion_hits(lines):
    """{line index: message} of the motion rule, exemptions not applied: a fixed duration, an
    animation that does not ask "Reduce motion" itself (in its block, an enclosing animation, Behavior
    or Transition, or a line that names its id), a Behavior without a motion.js token in its block."""
    stacks, ends = qml_blocks(lines)
    hits = {}

    def block(k):
        return "\n".join(lines[k:ends.get(k, k) + 1])

    def started_asking(k):
        """The animation opened at line k is started from code that asks "Reduce motion" first: a line
        that names its id, in a block that asks before that line."""
        ident = re.search(r"\bid:\s*(\w+)", block(k))
        if not ident:
            return False
        for j, x in enumerate(lines):
            if k <= j <= ends.get(k, k) or not re.search(rf"\b{ident.group(1)}\.", x) or not stacks[j]:
                continue
            if ASKS_REDUCED.search("\n".join(lines[stacks[j][-1]:j + 1])):
                return True
        return False

    for i, l in enumerate(lines):
        if l.lstrip().startswith("//"):
            continue
        # A time of its own anywhere in the expression (`rare ? 1100 : 800`); a factor on a
        # token (`M.microMs(cfg) / 2`) and a base inside one (`M.ms(cfg, 200)`) pass.
        if re.search(r"\bduration:", l) and re.search(r"(?<![\w.])(?<![*/]\s)(?<![*/])(?:[1-9]\d*|0?\.\d+)\b(?!\s*[*/])",
                                                    strip_motion_calls(l.split("duration:", 1)[1])):
            hits.setdefault(i, []).append("fixed duration; use M.microMs(cfg) / M.ms(cfg, base), or mark it `// motion-exempt: <why>`")
        if ANIMATION.match(l):
            # Itself and the animations, Behaviors and Transitions around it.
            chain = [i] + [k for k in reversed(stacks[i]) if re.match(r"\s*(?:\w+\.)?(?:\w*Animation|Behavior|Transition)\b", lines[k])]
            if not any(re.search(r"M\.(microMs|moveMs|stateMs)", block(k)) or ASKS_REDUCED.search(block(k)) or started_asking(k) for k in chain):
                hits.setdefault(i, []).append("animation that ignores \"Reduce motion\"; ask M.reduced(cfg) (kit/motion/motion.js) in it, around it or where it starts, and skip or shorten it, or mark it `// motion-exempt: <why>`")
        if re.match(r"\s*Behavior on \w+", l) and "M." not in block(i):
            hits.setdefault(i, []).append("Behavior without a motion.js token (M.microMs, M.speed, …)")
        if MOVING.match(l) and "M.microMs" in block(i):
            hits.setdefault(i, []).append("a Behavior that moves or sizes something still slides with \"Reduce motion\"; time it with M.moveMs(cfg)")
        # The same for an animation in a Transition (displaced, move, add, remove …) that names a
        # moving property in its own `property:` / `properties:`.
        if ANIMATION.match(l) and any(re.match(r"\s*(?:\w+\s*:\s*)?Transition\b", lines[k]) for k in stacks[i]):
            own = "\n".join(lines[j] for j in range(i, ends.get(i, i) + 1) if j == i or (stacks[j] and stacks[j][-1] == i))
            props = {p.strip() for m in ANIMATED_PROPS.finditer(own) for p in m.group(1).split(",")}
            if props & MOVING_PROPS and "M.microMs" in own:
                hits.setdefault(i, []).append("an animation in a Transition that moves or sizes something still slides with \"Reduce motion\"; time it with M.moveMs(cfg)")
    return hits


def lint_motion(reg):
    """STANDARDS.md motion rules: timings come from motion.js, Behaviors use its tokens."""
    before = common.fails
    files = 0
    for p in all_parts(reg):
        for f in part_files(p, (".qml",)):
            if f.is_relative_to(KIT / "motion"):
                continue
            files += 1
            lines = read_text(f).splitlines()
            report_exempt(f, lines, "motion", motion_hits(lines))
    if common.fails == before:
        report("ok", f"motion rules: {files} QML files, no fixed timings outside motion.js, each animation asks \"Reduce motion\"")


# "Reduce motion" means no geometry change (rule 3): an Appear's raw progress `p` runs
# 0 to 1 with it too, so outside kit/motion it may only decide opacity, visible or enabled; a size
# or a place takes `room`, `travel`, `s` or `lift`.
APPEAR_ID = re.compile(r"\bAppear\s*\{[^{}]*?\bid:\s*(\w+)", re.S)
P_ALLOWED = {"opacity", "visible", "enabled"}


def appear_progress_problems(text):
    """[(line, binding)] for each binding outside opacity/visible/enabled that reads `<appear>.p`."""
    ids = APPEAR_ID.findall(text)
    if not ids:
        return []
    use = re.compile(r"\b(?:" + "|".join(map(re.escape, ids)) + r")\.p\b")
    bad = []
    for i, line in enumerate(text.splitlines()):
        if not use.search(line):
            continue
        m = re.match(r"\s*(?:(?:readonly|required)\s+)*(?:property\s+[\w<>.]+\s+)?([\w.]+)\s*:", line)
        name = m.group(1).split(".")[-1] if m else ""
        if name not in P_ALLOWED:
            bad.append((i + 1, line.strip()))
    return bad


def lint_appear_progress():
    bad = []
    for root in (KIT, PARTS, SURFACES):
        for f in repo_files(root):
            if f.suffix == ".qml" and not f.is_symlink() and not f.is_relative_to(KIT / "motion"):
                bad += [f"{rel(f)}:{n}: {line}" for n, line in appear_progress_problems(read_text(f))]
    if bad:
        report("FAIL", "an Appear's raw progress sizes or moves something (\"Reduce motion\" still animates it; take room, travel, s or lift): " + ", ".join(bad[:6]))
    else:
        report("ok", "no Appear's raw progress sizes or moves anything outside kit/motion")


# Colours come from roles: kit/qs/Colours.qml in surfaces and popouts, `look` in bar widgets,
# Ui on settings pages, all from the theme with kit/qs/palette.js under it. A literal colour is
# excused on its line (or the line before) with `// colour-exempt: <why>`, a whole file with
# `colour-exempt-file`.
COLOUR_LITERAL = re.compile(r'"(white|black)"|"#[0-9a-fA-F]{3,8}"|\bQt\.(rgba|rgb|hsla|hsva)\(')
COLOUR_OWNERS = {KIT / "qs/palette.js"}
# A hand-made alpha: Qt.alpha(<role>, <number>) is a state layer written again. Take the
# level (Colours.hoverLevel, look.states.hover, Ui.hoverLevel …); drawn shading says why.
def alpha_literal(line):
    """True when a Qt.alpha(<colour>, <level>) in the line has a plain number as its level, or as
    one side of a `? :` (a value computed from a setting, `opacity / 100`, is fine)."""
    for m in re.finditer(r"Qt\.alpha\(", line):
        depth, i, args, start = 1, m.end(), [], m.end()
        while i < len(line) and depth:
            c = line[i]
            if c in "([{":
                depth += 1
            elif c in ")]}":
                depth -= 1
            elif c == "," and depth == 1:
                args.append(line[start:i])
                start = i + 1
            i += 1
        args.append(line[start:i - 1])
        if len(args) > 1 and any(re.fullmatch(r"\s*\d*\.\d+\s*", part) for part in re.split(r"[?:]", args[1])):
            return True
    return False
ALPHA_OWNERS = {KIT / "qs/palette.js", KIT / "qs/Colours.qml"}


def opacity_literal(line):
    """True when an `opacity:` is set to a level of its own: a number other than 0 and 1, or
    one as a side of a `? :`. Levels are the state layers and quiet/track (Colours.quietLevel …)."""
    code = re.sub(r"\s//\s.*$", "", line)
    m = re.search(r"(?<![\w.])opacity\s*:\s*(.+)$", code) or OWN_OPACITY.match(code)
    if not m:
        return False
    expr = re.sub(r'"[^"]*"|\'[^\']*\'', '""', m.group(m.lastindex))
    return any(re.fullmatch(r"\s*\(?\s*\d*\.\d+\s*\)?\s*", part) for part in re.split(r"[?:]|\?\?", expr)) \
        or bool(OPACITY_PRODUCT.search(expr))


# A level in a product (`x * 0.45`, `0.85 * k`) and a property of a file's own named for one.
OWN_OPACITY = re.compile(r"^\s*(?:(?:readonly|required)\s+)*property\s+(?:real|var)\s+(\w*Opacity)\s*:\s*(.+)$")
OPACITY_PRODUCT = re.compile(r"\*\s*\(?\s*\d*\.\d+(?![\w.])|(?<![\w.])\d*\.\d+\s*\)?\s*\*")


# A member of the kit that nothing uses: a `property`, `function` or `signal` of a kit QML
# file, or a top-level `function` of a kit JS file, named nowhere but in its own declaration, in
# the kit or anywhere else in the repo (`on<Name>`/`on<Name>Changed` count as a use). It goes, or
# says who it is kept for with `// api: <who>` on its line or the line before.
# The kit's words (KIT.md "Words"): a member of the kit named with a word it retired fails.
RETIRED_WORDS = {"tapped": "clicked", "activated": "clicked", "acted": "clicked", "lead": "leading", "trail": "trailing",
                 "under": "below", "subtitle": "description", "subtitleLines": "descriptionLines", "titleLines": "textLines",
                 "titleItem": "textItem", "subtitleItem": "descriptionItem", "labelText": "label", "supportingText": "description",
                 "isError": "error", "leftIconName": "iconName", "tooltipText": "text", "leadSize": "leadingSize", "hasBody": "hasBelow"}
KIT_MEMBER = re.compile(r"^\s*(?:(?:readonly|required|default)\s+)*property\s+[\w<>.]+\s+(\w+)|^\s*function\s+(\w+)\s*\(|^\s*signal\s+(\w+)", re.M)
WORD = re.compile(r"[A-Za-z_]\w*")


# A surface reads a setting as `Config.conf.<key>`; a `Config.qml` line that only gives a
# key a second name (`readonly property bool x: conf.y`) hides its readers from a grep.
CONFIG_ALIAS = re.compile(r"^\s*(?:readonly\s+)?property\s+[\w<>.]+\s+(\w+)\s*:\s*(\w*[cC]onf)\.(\w+)\s*(?://.*)?$")


def config_alias_hits(text):
    return [(n + 1, m.group(1), m.group(2), m.group(3)) for n, line in enumerate(text.splitlines()) if (m := CONFIG_ALIAS.match(line))]


def lint_config_aliases():
    before = common.fails
    files = sorted(p for p in (REPO / "surfaces").glob("*/Config.qml")) + [REPO / "templates/surface/qs/Config.qml"]
    for f in files:
        for line, name, conf, key in config_alias_hits(read_text(f)):
            report("FAIL", f"{rel(f)}:{line}: `{name}` only renames {conf}.{key}; read `Config.{conf}.{key}` where it is used")
    if common.fails == before:
        report("ok", f"surface settings: {len(files)} Config.qml, each setting read as Config.conf.<key>")


# One id for one role. A popout's root is `popout`; a shell.qml's surface (its first object
# with an id) is `surface`. Settings, the dock and the greeter run several windows with no one surface.
SHELLS_WITHOUT_SURFACE = {"settings", "dock", "greeter"}
ROOT_ID = re.compile(r"^    id:\s*(\w+)", re.M)
CHILD_ID = re.compile(r"^        id:\s*(\w+)", re.M)


def surface_name_hits():
    bad = []
    for f in sorted(PARTS.glob("*/Popout.qml")):
        m = ROOT_ID.search(read_text(f))
        if m and m.group(1) != "popout":
            bad.append(f"{rel(f)}: root id `{m.group(1)}`, not `popout`")
    for f in sorted(SURFACES.glob("*/shell.qml")):
        if f.parent.name in SHELLS_WITHOUT_SURFACE:
            continue
        m = CHILD_ID.search(read_text(f))
        if m and m.group(1) != "surface":
            bad.append(f"{rel(f)}: the surface's id is `{m.group(1)}`, not `surface`")
    return bad


def lint_surface_names():
    bad = surface_name_hits()
    if bad:
        report("FAIL", "one id per role (DEVELOPING.md → Surface files): " + "; ".join(bad[:6]))
    else:
        report("ok", "ids: every popout's root is `popout`, every shell's surface `surface`")


def lint_kit_members():
    before = common.fails
    uses = {}
    for f in repo_files():
        if f.suffix not in (".qml", ".js", ".mjs", ".py", ".lua", ".json", ".sh") or f.is_symlink() or not f.is_file():
            continue
        for w in WORD.findall(read_text(f, errors="ignore")):
            uses[w] = uses.get(w, 0) + 1
    n = 0
    for f in repo_files(KIT):
        if f.suffix not in (".qml", ".js") or f.is_symlink():
            continue
        text = read_text(f)
        lines = text.splitlines()
        for m in KIT_MEMBER.finditer(text):
            name = m.group(1) or m.group(2) or m.group(3)
            if re.match(r"on[A-Z]", name):
                continue
            n += 1
            if name in RETIRED_WORDS:
                report("FAIL", f"{rel(f)}:{text.count(chr(10), 0, m.start()) + 1}: `{name}` is a retired word; the kit says `{RETIRED_WORDS[name]}` (KIT.md, Words)")
                continue
            cap = name[0].upper() + name[1:]
            if uses.get(name, 0) > 1 or uses.get("on" + cap, 0) or uses.get("on" + cap + "Changed", 0):
                continue
            at = text.count("\n", 0, m.start())
            if "api:" in lines[at] or (at > 0 and "api:" in lines[at - 1]):
                continue
            report("FAIL", f"{rel(f)}:{at + 1}: {name} is used nowhere; remove it, or say who it is kept for with `// api: <who>`")
    if common.fails == before:
        report("ok", f"kit members: {n} properties and functions of the kit, each used somewhere")


def lint_colours():
    before = common.fails
    files = 0
    for f in repo_files(SURFACES) + repo_files(PARTS) + repo_files(KIT):
        if f.suffix not in (".qml", ".js") or f.is_symlink() or f in COLOUR_OWNERS:
            continue
        files += 1
        lines = read_text(f).splitlines()
        hits = {}
        for i, l in enumerate(lines):
            if l.lstrip().startswith("//"):
                continue
            if COLOUR_LITERAL.search(re.sub(r"\s//\s.*$", "", l)):
                hits.setdefault(i, []).append("a colour literal; take a role (Colours.text, Colours.hover, look.surfaceText, Ui.surfaceText …), "
                                              "or mark it `// colour-exempt: <why>`")
            if alpha_literal(l) and f not in ALPHA_OWNERS:
                hits.setdefault(i, []).append("an alpha of its own; take a state layer (Colours.hoverLevel, look.states.hover, Ui.hoverLevel …), "
                                              "or mark drawn shading `// colour-exempt: <why>`")
            if opacity_literal(l) and f.suffix == ".qml":
                hits.setdefault(i, []).append("an opacity of its own; take a level (Colours.disabledLevel, Colours.quietLevel, look.states.quiet, "
                                              "Ui.quietLevel …), or mark it `// colour-exempt: <why>`")
        report_exempt(f, lines, "colour", hits)
    if common.fails == before:
        report("ok", f"colours: {files} QML/JS files in surfaces/, parts/, kit/ take their colours from roles")


# A span of time is written by kit/bar/duration.js: short, spoken, ago, until, days. A unit
# glued on by hand ("+ \" min\"", "+ \"m\"") is a seventh way.
DURATION_GLUED = re.compile(r'\+\s*"\s?(?:min|h|m|s|days?)(?:\s+(?:ago|left))?"')
DURATION_OWNER = KIT / "bar/duration.js"


def lint_durations():
    before = common.fails
    files = 0
    for f in repo_files(SURFACES) + repo_files(PARTS) + repo_files(KIT):
        if f.suffix not in (".qml", ".js") or f.is_symlink() or f == DURATION_OWNER or "/lib/" in str(f):
            continue
        files += 1
        for i, l in enumerate(read_text(f).splitlines()):
            if not l.lstrip().startswith("//") and DURATION_GLUED.search(l):
                report("FAIL", f"{rel(f)}:{i + 1}: a span of time glued by hand; write it with kit/bar/duration.js (short, spoken, ago, until, days)")
    if common.fails == before:
        report("ok", f"durations: {files} QML/JS files write a span of time through kit/bar/duration.js")


# Drift's own notifications go through one helper with one app name: kit/qs/notify.js in QML,
# helpers.notify_args in Python. The two shell scripts and lid.lua keep their one line, with "-a Drift".
NOTIFY_HELPERS = {"kit/qs/notify.js", "bin/drift_lib/helpers.py"}
NOTIFY_SHELL = {"bin/drift-record", "bin/drift-screenshot", "hypr/drift/lid.lua"}
# A program name in quotes (an argv), or a command line that runs it with options.
NOTIFY_SEND = re.compile(r"""["']notify-send["']|(?:^|[\s;|&(\[])notify-send\s+-""")


def lint_notify():
    before = common.fails
    n = 0
    for f in repo_files(SURFACES) + repo_files(PARTS) + repo_files(KIT) + repo_files(REPO / "bin") + repo_files(REPO / "hypr"):
        name = str(f.relative_to(REPO))
        if f.is_symlink() or name in NOTIFY_HELPERS or name in ("bin/drift_lib/testing.py", "bin/drift_lib/lint.py") or "/lib/" in name:
            continue
        if not (f.suffix in (".qml", ".js", ".py", ".lua") or (f.parent == REPO / "bin" and not f.suffix)):
            continue
        n += 1
        text = read_text(f, errors="ignore")
        for i, l in enumerate(text.splitlines() if NOTIFY_SEND.search(text) else []):
            code = l.split("#", 1)[0] if f.suffix in ("", ".py") else l.split("--", 1)[0] if f.suffix == ".lua" else l.split("//", 1)[0]
            if not NOTIFY_SEND.search(code):
                continue
            if name in NOTIFY_SHELL and "-a Drift" in code:
                continue
            report("FAIL", f"{name}:{i + 1}: notify-send by hand; use kit/qs/notify.js (QML) or helpers.notify_args (Python), app name Drift")
    if common.fails == before:
        report("ok", f"notifications: {n} files send Drift's notifications through notify.js / notify_args, as Drift")


# Sizes come from the scales (kit/qs/scale.js): `Sizes` in surfaces, popouts and the kit,
# `look` in bar widgets, `Ui` on settings pages. A radius, text size, gap, margin, padding or icon
# size written as a number fails; 0 and 1 are not sizes, and `/ 2` makes a pill. Excused on its line
# (or the line before) with `// size-exempt: <why>`, a whole file with `size-exempt-file`. A font
# family is `Sizes.font` / `Sizes.mono` (look.fontFamily / monoFamily, Ui.fontFamily / monoFamily).
SIZE_OWNERS = {KIT / "qs/scale.js", KIT / "qs/Sizes.qml", KIT / "qs/Ui.qml", KIT / "qs/look.js"}
SIZE_PROP = re.compile(
    r"^\s*(?:readonly\s+)?(?:property\s+\w+\s+)?(?:\w+\.)*"
    r"(radius|(?:top|bottom)(?:Left|Right)?Radius|pixelSize|pointSize|(?:row|column)?[sS]pacing|margins|(?:left|right|top|bottom)Margin"
    r"|(?:left|right|top|bottom|horizontal|vertical)?[pP]adding|size|iconSize|implicitSize|textSize)\s*:\s*(.+)$")
# A property of a file's own whose name says it is a size: `property int pillGap: 2`; a
# `pad` or an `inset` too (a panel's inset is Sizes.panelPad or Sizes.popoutPad).
SIZE_OWN_PROP = re.compile(r"^\s*(?:readonly\s+|required\s+)*property\s+(?:int|real)\s+(\w*(?:gap|padding|margin|radius|spacing|pad|inset)\w*)\s*:\s*(.+)$", re.I)
# A place set to a bare number in a surface or a popout: `x: 20`, which is where a panel's
# inset hid. Width and height are left alone: most of their numbers are honest measures.
# A round shape by hand: `radius: height / 2`, `width / 2`, `d / 2`, `Math.min(w, h) / 2`.
# A pill takes "Corner rounding" with Sizes.pill(h) / Ui.pill(h), a true circle says so with
# Sizes.circle(d) / Ui.circle(d).
HALF_RADIUS = re.compile(r"(?:\bradius|Radius)\s*:[^;]*(?:\b(?:height|width|d|thick|size)\b|\))\s*/\s*2(?![\d.])")
PLACE_LITERAL = re.compile(r"^\s*(x|y)\s*:\s*-?(\d+(?:\.\d+)?)\s*$")
# A widget's popout, every file of it (Quick Settings' pages too), takes its widths, heights
# and places from the scales too
# (Sizes.popoutNormal, Sizes.controlS, Sizes.rowS, Sizes.meter, Sizes.iconL …): a bare number
# there fails.
MEASURE_LITERAL = re.compile(r"^\s*(width|height|x|y)\s*:\s*-?(\d+(?:\.\d+)?)\s*$")

SIZE_NUMBER = re.compile(r"(?<![\w.])(\d+(?:\.\d+)?)(?![\w.])")
FONT_LITERAL = re.compile(r'\bfont\.family:\s*.*"(?!Material Symbols)[^"]+"')

def size_literal(stmt):
    """The first literal size in one QML statement, or None."""
    m = SIZE_PROP.match(stmt) or SIZE_OWN_PROP.match(stmt)
    if not m:
        return None
    expr = re.sub(r'"[^"]*"|\'[^\']*\'', '""', m.group(2))
    for n in SIZE_NUMBER.finditer(expr):
        v = n.group(1)
        if float(v) in (0, 1):
            continue
        if re.search(r"/\s*$", expr[:n.start()]):  # a divisor: `/ 2` makes a pill, `/ 100` a factor
            continue
        return f"{m.group(1)}: {v}"
    return None


# widths, heights and places read like the sizes above, every number of the expression (a
# bare `x: 20` was all the old rule saw): `x: icon.x + 22 + 12`, `height: visible ? 52 : 0`. A
# number under 3 (a hairline), a divisor and a factor of a step (`Sizes.spaceM * 2`) pass. Also read
# everywhere: implicit sizes, `border.width`, `Layout.*Width/Height`, `letterSpacing` and a file's
# own property named for a measure (`property real rowH: 34`).
MEASURE_EXPR = re.compile(r"^\s*(width|height|x|y)\s*:\s*(.+)$")
GEOMETRY_PROP = re.compile(
    r"^\s*(?:(?:readonly|required)\s+)*(?:property\s+\w+\s+)?"
    r"(implicitWidth|implicitHeight|border\.width|Layout\.(?:preferred|minimum|maximum)(?:Width|Height)|font\.letterSpacing|letterSpacing)\s*:\s*(.+)$")
OWN_MEASURE = re.compile(r"^\s*(?:(?:readonly|required)\s+)*property\s+(?:int|real)\s+(\w*(?:Height|Width|H|W))\s*:\s*(.+)$")
STEP = r"(?:Sizes|Ui|look|l)\.\w+"


def geometry_number(expr):
    """The first number of 3 or more in a measure's expression that is not a divisor or a step's
    factor, or None."""
    expr = re.sub(r'"[^"]*"|\'[^\']*\'', '""', expr)
    for n in SIZE_NUMBER.finditer(expr):
        v = n.group(1)
        if abs(float(v)) < 3:
            continue
        before, after = expr[:n.start()], expr[n.end():]
        if re.search(r"/\s*$", before):
            continue
        if re.search(STEP + r"\s*\*\s*$", before) or re.match(r"\s*\*\s*" + STEP, after):
            continue
        return v
    return None


def geometry_literal(stmt, measures=False, places=False):
    """The first measure written as a number in one QML statement, or None: `measures`
    reads width and height (a popout), `places` x and y (a surface or a popout)."""
    m = GEOMETRY_PROP.match(stmt) or OWN_MEASURE.match(stmt)
    if not m:
        m = MEASURE_EXPR.match(stmt)
        if not m or not ((measures and m.group(1) in ("width", "height")) or (places and m.group(1) in ("x", "y"))):
            return None
    v = geometry_number(m.group(2))
    return f"{m.group(1)}: {v}" if v else None


# An own property bound to a measure by its use: its name read in a width, height, size or
# place anywhere (`size: Config.favoriteSize * l.s`, `x: cal.weekCol`), whatever it is called.
MEASURE_USE = re.compile(r"^\s*(?:width|height|x|y|implicitWidth|implicitHeight|size|iconSize|radius|spacing|"
                         r"anchors\.\w*[mM]argins?|Layout\.\w+|cellWidth|cellHeight|contentWidth|contentHeight|"
                         r"(?:left|right|top|bottom)?[pP]adding)\s*:\s*(.+)$")
OWN_NUMBER = re.compile(r"^\s*(?:(?:readonly|required)\s+)*property\s+(?:int|real)\s+(\w+)\s*:\s*(.+)$")


def measure_names(files):
    """The names read in a measure's expression in any of `files` (the last part of `a.b.name`)."""
    names = set()
    for f in files:
        for l in read_text(f).splitlines():
            for stmt in re.split(r"[;{]", re.sub(r"\s//\s.*$", "", l)):
                m = MEASURE_USE.match(stmt)
                if m:
                    names.update(w.split(".")[-1] for w in re.findall(r"[A-Za-z_][\w.]*", m.group(1)))
    return names


def own_measure(stmt, names):
    """`name: number` of an own property written as a number and read in a measure, or None."""
    m = OWN_NUMBER.match(stmt)
    if not m or m.group(1) not in names:
        return None
    v = geometry_number(m.group(2))
    return f"{m.group(1)}: {v}" if v else None


def lint_sizes(reg):
    before = common.fails
    files = 0
    popouts = set()
    for p in reg["parts"]:
        if p["kind"] == "widget" and (PARTS / p["id"] / "Widget.qml").is_file():
            popouts.update(f for f, _ in popout_files(PARTS / p["id"]) if f.name != "Widget.qml")
    placed = popouts | set(f for f in repo_files(SURFACES) if f.suffix == ".qml")
    surfaces = set(f for f in repo_files(SURFACES) if f.suffix == ".qml")
    qml = [f for f in repo_files(SURFACES) + repo_files(PARTS) + repo_files(KIT)
           if f.suffix == ".qml" and not f.is_symlink() and f not in SIZE_OWNERS]
    names = measure_names(qml)
    for f in qml:
        files += 1
        lines = read_text(f).splitlines()
        hits = {}
        for i, l in enumerate(lines):
            if l.lstrip().startswith("//"):
                continue
            code = re.sub(r"\s//\s.*$", "", l)
            found = [h for h in (size_literal(stmt) for stmt in re.split(r"[;{]", code)) if h]
            if f in popouts:
                for stmt in re.split(r"[;{]", code):
                    m = MEASURE_LITERAL.match(stmt)
                    if m and float(m.group(2)) >= 3:
                        found.append(f"{m.group(1)}: {m.group(2)}, a popout's measure (Sizes.controlS, Sizes.rowS, Sizes.meter, Sizes.iconL …)")
            if f in placed and not found:
                for stmt in re.split(r"[;{]", code):
                    m = PLACE_LITERAL.match(stmt)
                    if m and float(m.group(2)) >= 3:
                        found.append(f"{m.group(1)}: {m.group(2)}, a panel's inset (Sizes.panelPad, Sizes.popoutPad) or a step")
            if not found:
                g = [h for h in (geometry_literal(stmt, f in popouts or f in surfaces, f in placed) or own_measure(stmt, names)
                                 for stmt in re.split(r"[;{]", code)) if h]
                if g:
                    hits[i] = (f"a measure written as a number ({g[0]}); take a step (Sizes.controlM, Sizes.rowS, "
                               "Sizes.iconL, Sizes.spaceM …, Ui.* on settings pages, look.* in bar widgets), or mark it "
                               "`// size-exempt: <why>`")
            if FONT_LITERAL.search(code):
                found.append("a font family by name")
            if not found and HALF_RADIUS.search(code):
                hits[i] = ("a round shape by hand; a pill (button, chip, tab, track, selection bar) is Sizes.pill(height) and "
                           "follows Corner rounding, a true circle (avatar, dot, knob, round icon button) is Sizes.circle(width) "
                           "(Ui.* on settings pages), or mark it `// size-exempt: <why>`")
            if found:
                hits[i] = (f"a literal size ({found[0]}); take a step of the scales (Sizes.radiusM, Sizes.textS, "
                           "Sizes.spaceS, Sizes.iconM, Sizes.mono; look.* in bar widgets, Ui.* on settings pages), "
                           "or mark it `// size-exempt: <why>`")
        report_exempt(f, lines, "size", hits)
    if common.fails == before:
        report("ok", f"sizes: {files} QML files in surfaces/, parts/, kit/ take radius, text, gap, inset and icon sizes from the scales, "
                     "round shapes from Sizes.pill / Sizes.circle")


# The fonts have one home, parts/style/defaults.js: a .js file that writes one of their names
# again (kit/qs/look.js read them through ui-defaults.js) fails.
# A PillButton's size is `size: "s" | "m" | "l"`: `tall:` or `wide:` on one in parts/ or
# surfaces/ fails (a layout that shares out a row sets `width`). The element a property sits in is
# the nearest open `Name {`.
PILL_TOKEN = re.compile(r"\b([A-Z][\w.]*)\s*\{|\{|\}|\b(tall|wide)\s*:")


def pill_size_props(text):
    """Line numbers (0-based) and names of `tall:` / `wide:` set inside a PillButton."""
    found, stack = [], []
    for i, line in enumerate(text.splitlines()):
        code = re.sub(r'"(?:[^"\\]|\\.)*"', '""', re.sub(r"\s*//.*$", "", line))
        for m in PILL_TOKEN.finditer(code):
            if m.group(2):
                if stack and stack[-1] == "PillButton":
                    found.append((i, m.group(2)))
            elif m.group(0) == "}":
                if stack:
                    stack.pop()
            else:
                stack.append(m.group(1) or "")
    return found


def lint_pill_sizes():
    before = common.fails
    for f in repo_files(SURFACES) + repo_files(PARTS):
        if f.suffix != ".qml" or f.is_symlink():
            continue
        for i, name in pill_size_props(read_text(f)):
            report("FAIL", f"{rel(f)}:{i + 1}: a PillButton's {name}; take `size: \"s\"`, `\"m\"` or `\"l\"` "
                           "(DialogButtons sets \"l\" in a prompt), or set `width` for a layout that shares out a row")
    if common.fails == before:
        report("ok", "pill buttons: parts/ and surfaces/ size them with `size`, not tall or wide")


def lint_font_defaults():
    before = common.fails
    d = read_defaults(PARTS / "style/defaults.js")[0] or {}
    names = {v for k, v in d.items() if k in ("font", "monoFont") and isinstance(v, str)}
    files = 0
    for f in repo_files(SURFACES) + repo_files(PARTS) + repo_files(KIT):
        if f.suffix != ".js" or f.is_symlink() or f.name == "defaults.js":
            continue
        files += 1
        for i, l in enumerate(read_text(f).splitlines()):
            code = re.sub(r"\s//\s.*$", "", l)
            for n in names:
                if re.search(rf'["\']{re.escape(n)}["\']', code):
                    report("FAIL", f"{rel(f)}:{i + 1}: the font \"{n}\" is written again; read it from parts/style/defaults.js "
                                   "(kit/qs: .import \"ui-defaults.js\" as UI)")
    if common.fails == before:
        report("ok", f"fonts: {files} .js files take the font names from parts/style/defaults.js")


# The shared controls: one of each in the kit, nothing drawn again in a surface or a part.
CONTROLS = [
    (re.compile(r"^\s*TextInput\s*\{"), KIT / "qs/DriftInput.qml",
     "a text field of its own; use DriftInput (kit/qs: kind plain, search or secret)"),
]


SCROLLABLE = re.compile(r"^\s*(Flickable|ListView|GridView)\s*\{")

# A folder or helper worked out by hand: `env("HOME") + "/.`, `env("XDG_…_HOME") ||`,
# `env("XDG_RUNTIME_DIR") ||`. kit/qs/Paths.qml is the one place: config, state, cache, their
# homes, runtime, tool(name).
PATH_BY_HAND = re.compile(r'env\("HOME"\)\s*\+\s*"/\.|env\("XDG_\w+"\)\s*\|\|')
PATHS_QML = KIT / "qs/Paths.qml"


def lint_paths():
    before = common.fails
    files = 0
    for f in repo_files(SURFACES) + repo_files(PARTS) + repo_files(KIT):
        if f.suffix not in (".qml", ".js") or f.is_symlink() or f == PATHS_QML:
            continue
        files += 1
        lines = read_text(f).splitlines()
        hits = {i: "a folder or helper worked out by hand; use Paths (kit/qs: config, state, cache, configHome, "
                   "stateHome, cacheHome, runtime, tool(name)), or mark it `// path-exempt: <why>`"
                for i, l in enumerate(lines) if PATH_BY_HAND.search(l)}
        report_exempt(f, lines, "path", hits)
    if common.fails == before:
        report("ok", f"paths: {files} QML and JS files find folders and helpers through Paths")


# The runtime and data folders: a QML file builds a path under Paths.runtime only through
# RuntimeDir (kit/qs); a program falls back to /run/user/<uid>, never to /tmp, which everyone may
# write to (drift_lib.paths.RUNTIME, `drift.runtime` in hypr/drift/core.lua, `${XDG_RUNTIME_DIR:-/run/user/$(id -u)}`
# in sh), and finds $XDG_DATA_HOME through drift_lib.paths.DATA_HOME.
RUNTIME_BY_HAND = re.compile(r'Paths\.runtime\s*\+\s*"/')
TMP_FALLBACK = re.compile(r'XDG_RUNTIME_DIR(?:"\)|\}|:-)[^\n]{0,12}/tmp|XDG_RUNTIME_DIR:-/tmp')
DATA_BY_HAND = re.compile(r'environ(?:\.get\(|\[)"XDG_DATA_HOME"|getenv\("XDG_DATA_HOME"\)')
RUNTIME_KIT = {KIT / "qs/RuntimeDir.qml", PATHS_QML}


def lint_runtime_paths():
    before = common.fails
    files = 0
    for f in repo_files(REPO):
        if f.is_symlink() or not f.is_file() or f.is_relative_to(TESTS) or f.name in ("testing.py", "lint.py") or f in RUNTIME_KIT:
            continue
        top = f.relative_to(REPO).parts[0]
        if top not in ("bin", "parts", "surfaces", "kit", "hypr", "session", "systemd"):
            continue
        if f.suffix not in (".qml", ".js", ".py", ".lua", ".sh", "") and not f.suffix == ".service":
            continue
        try:
            lines = read_text(f).splitlines()
        except (UnicodeDecodeError, OSError):
            continue
        files += 1
        hits = {}
        drawn = f.suffix in (".qml", ".js")
        for i, l in enumerate(lines):
            if "runtime" not in l and "XDG_" not in l:
                continue
            if drawn and RUNTIME_BY_HAND.search(l):
                hits[i] = "a path under Paths.runtime by hand; take RuntimeDir { name } (kit/qs), or mark it `// path-exempt: <why>`"
            elif TMP_FALLBACK.search(l):
                hits[i] = "falls back to /tmp without XDG_RUNTIME_DIR; take /run/user/<uid> (drift_lib.paths.RUNTIME, drift.runtime in Lua)"
            elif DATA_BY_HAND.search(l) and f.name != "paths.py":
                hits[i] = "reads XDG_DATA_HOME itself; take drift_lib.paths.DATA_HOME"
        report_exempt(f, lines, "path", hits)
    if common.fails == before:
        report("ok", f"runtime and data folders: {files} files take RuntimeDir, /run/user/<uid> and DATA_HOME")


# Rule 5, one source each: HOME and the XDG variables are read in kit/qs/Paths.qml alone
# (home, configHome, stateHome, cacheHome, runtime). A read elsewhere worked out its own folder or
# fallback even when no "/." followed on the same line (a `home` property used further down).
ENV_READ = re.compile(r'Quickshell\.env\("(HOME|XDG_\w+)"\)')
# Reads that are left (one: the Time widget's `home`); the aim is 0.
ENV_KNOWN = 0


def lint_env_reads():
    before = common.fails
    files = 0
    hits = []
    for f in repo_files(SURFACES) + repo_files(PARTS) + repo_files(KIT):
        if f.suffix not in (".qml", ".js") or f.is_symlink() or f == PATHS_QML:
            continue
        files += 1
        lines = read_text(f).splitlines()
        covers, whole, _ = exempt_marks(lines, "path")
        hits += [f"{rel(f)}:{i + 1}: reads {ENV_READ.search(l).group(1)} itself; use Paths (kit/qs: home, configHome, "
                 "stateHome, cacheHome, runtime, tool(name)), or mark it `// path-exempt: <why>`"
                 for i, l in enumerate(lines) if ENV_READ.search(l) and i not in covers and whole is None]
    if len(hits) > ENV_KNOWN:
        for h in hits:
            report("FAIL", h)
    elif len(hits) < ENV_KNOWN:
        report("FAIL", f"environment: {len(hits)} reads left, ENV_KNOWN says {ENV_KNOWN}: lower it (bin/drift_lib/lint.py)")
    if common.fails == before:
        report("ok", f"environment: {files} QML and JS files read HOME and XDG_* only through Paths")

# A fixed wait before a check in a test: a Timer of 200 ms or more whose handler checks.
# Under load the thing checked comes later and the check flakes; TestRun.waitFor waits for it.
# A Timer of 10 s or more is the whole run's deadline, not a wait.
TIMER_OPEN = re.compile(r"\bTimer\s*\{")
TIMER_INTERVAL = re.compile(r"^\s*interval:\s*(\d+)\s*$", re.M)


def fixed_waits(text):
    """[(line index, ms)] of each Timer in `text` that waits 200 ms to 10 s, then calls check(."""
    out = []
    for m in TIMER_OPEN.finditer(text):
        i, depth = m.end(), 1
        while depth and i < len(text):
            depth += {"{": 1, "}": -1}.get(text[i], 0)
            i += 1
        block = text[m.start():i]
        iv = TIMER_INTERVAL.search(block)
        if iv and 200 <= int(iv.group(1)) < 10000 and re.search(r"\bcheck\(", block):
            out.append((text.count("\n", 0, m.start()), int(iv.group(1))))
    return out


def lint_test_waits():
    before = common.fails
    files = 0
    for f in repo_files(TESTS / "qml"):
        if f.suffix != ".qml" or f.is_symlink():
            continue
        files += 1
        text = read_text(f)
        hits = {i: f"a fixed wait of {ms} ms before a check: wait for what it checks with "
                   "TestRun's waitFor or steps (tests/qml/TestRun.qml), or mark it `// wait-exempt: <why>`"
                for i, ms in fixed_waits(text)}
        report_exempt(f, text.splitlines(), "wait", hits)
    if common.fails == before:
        report("ok", f"test waits: {files} QML tests wait for what they check, not a fixed time")


# A test's own step runner and its fixed waits: a step `[first, fn]` whose fn checks
# something and whose first element is not a condition on what it checks waited a fixed time for it
# (the "fails under load" issues): a number of any size, an
# expression (`shot.wait + 20`), or a condition that only reads the clock (`() => Date.now() - t.mark
# > 600`). TestRun's `steps` waits for a condition ([cond, fn]) and keeps [ms, fn] for "nothing
# happened" (`// step-exempt: <why>` above the step). A runner of its own (a Timer `stepTimer` or
# `poll`, or one that walks a `steps[…step…]` list) is a copy of TestRun's. Counted per file;
# STEP_WAITS_KNOWN held what was there when the rule came (221 in 29 files) and is empty since the
# last went: a file over its number fails.
STEP_RUNNER = re.compile(r"^\s*id:\s*(stepTimer|poll)\b|\bsteps\[\s*[\w.]*\bstep\s*\]", re.M)
STEP_FN = re.compile(r"\s*(?:\(\s*\)\s*=>|function\s*\()")
STEP_COND = re.compile(r"^\s*(?:\(\s*\)\s*=>|function\s*\()")
# A condition that reads the clock and nothing else (a fixed wait), and a call that makes the condition.
STEP_CLOCK = re.compile(r"^\(\s*\)\s*=>\s*Date\.now\(\)\s*-\s*[\w.]+\s*>=?\s*[\w.]+\s*$")
STEP_CALL = re.compile(r"^[\w.]+\(.*\)$", re.S)
STEP_WAITS_KNOWN = {}


def element_end(text, i):
    """The index of the comma or closing bracket that ends the array element starting at i."""
    depth, quote = 0, None
    while i < len(text):
        c = text[i]
        if quote:
            if c == "\\":
                i += 1
            elif c == quote:
                quote = None
        elif c in "\"'`":
            quote = c
        elif c in "([{":
            depth += 1
        elif c in ")]}":
            if depth == 0:
                return i
            depth -= 1
        elif c == "," and depth == 0:
            return i
        i += 1
    return i


def step_waits(text):
    """[(line index, what)] of each `[first, fn]` step whose fn calls check( and whose first element
    is no condition: a number of any size, an expression, or a condition on the clock alone."""
    out = []
    for m in re.finditer(r"\[", text):
        a = m.end()
        b = element_end(text, a)
        if b >= len(text) or text[b] != "," or not STEP_FN.match(text, b + 1):
            continue
        first = text[a:b].strip()
        if not first:
            continue
        end = element_end(text, b + 1)
        if not re.search(r"\bcheck\(", text[b:end]):
            continue
        if STEP_COND.match(first):
            if STEP_CLOCK.match(first):
                out.append((text.count("\n", 0, m.start()), "a wait on the clock"))
        elif STEP_CALL.match(first) or (re.fullmatch(r"[\w.]+", first) and re.search(
                rf"\bproperty\s+var\s+{first.split('.')[-1]}\s*:\s*(?:\(|function\b)|\bfunction\s+{first.split('.')[-1]}\s*\(", text)):
            continue  # a condition made by a call (t.still()) or held in a property of the file (idle)
        else:
            what = f"{first} ms" if first.isdigit() else f"`{' '.join(first.split())[:40]}`"
            out.append((text.count("\n", 0, m.start()), what))
    return out


def lint_step_waits():
    before = common.fails
    files = repo_files(TESTS / "qml") + [f for f in repo_files(SURFACES) if "tests" in f.relative_to(SURFACES).parts[1:-1]]
    counted, total = 0, 0
    for f in files:
        if f.suffix != ".qml" or f.is_symlink() or f.name == "TestRun.qml":
            continue
        counted += 1
        lines = read_text(f).splitlines()
        text = "\n".join(lines)
        covers, whole, bare = exempt_marks(lines, "step")
        found = step_waits(text)
        waits = [(i, what) for i, what in found if i not in covers and whole is None]
        for i in bare:
            report("FAIL", f"{rel(f)}:{i + 1}: `step-exempt` without a reason; write `// step-exempt: <why>`")
        for i in sorted(set(covers.values()) - {covers[k] for k, _ in found if k in covers}):
            report("FAIL", f"{rel(f)}:{i + 1}: a `step-exempt` that excuses nothing: no fixed-wait step with a check "
                           "follows it; take it out")
        runner = bool(STEP_RUNNER.search(text))
        n = len(waits) + (1 if runner else 0)
        total += n
        known = STEP_WAITS_KNOWN.get(rel(f), 0)
        if n > known:
            where = ", ".join(f"{i + 1} ({what})" for i, what in waits[:6]) + (" …" if len(waits) > 6 else "")
            report("FAIL", f"{rel(f)}: {len(waits)} fixed wait(s) before a check{' and a step runner of its own' if runner else ''} "
                           f"(lines {where or '-'}), {known} allowed (STEP_WAITS_KNOWN): use TestRun's steps with "
                           "[cond, fn] (tests/qml/TestRun.qml), [ms, fn] only for \"nothing happened\" with `// step-exempt: <why>`")
        elif n < known:
            report("FAIL", f"{rel(f)}: {n} fixed wait(s) and runners, STEP_WAITS_KNOWN says {known}: lower it to {n} in "
                           "bin/drift_lib/lint.py (it only goes down)")
    for name in sorted(set(STEP_WAITS_KNOWN) - {rel(f) for f in files}):
        report("FAIL", f"{name}: in STEP_WAITS_KNOWN but gone; take it out")
    if common.fails == before:
        report("ok", f"test steps: {counted} QML tests add no fixed wait before a check ({total} known, going down)")


# A shadow tuned at the call site: DriftShadow (kit/qs) holds the one shadow Appearance →
# Shadow switches; a panel with its own blur, opacity or offset looks different from the rest.
SHADOW_VALUE = re.compile(r"\bshadow(Blur|Opacity|VerticalOffset|HorizontalOffset)\s*:")


def lint_shadow_values():
    before = common.fails
    files = 0
    for f in repo_files(SURFACES) + repo_files(PARTS):
        if f.suffix != ".qml" or f.is_symlink():
            continue
        files += 1
        for i, l in enumerate(read_text(f).splitlines()):
            if SHADOW_VALUE.search(l):
                report("FAIL", f"{rel(f)}:{i + 1}: shadow values of its own; use `DriftShadow` (kit/qs) as it is, "
                               "or give it a named variant there")
    if common.fails == before:
        report("ok", f"shadows: {files} QML files in surfaces/ and parts/ use DriftShadow's values")


# A time on a slider (STANDARDS: "A slider is for a real continuum (size, opacity);
# thresholds get presets"): durations get DriftSegments or DriftSelect with the values people pick.
TIME_SLIDER = re.compile(r'\bDriftSlider\s*\{[^\n]*\bunit:\s*"(ms|s|sec|min|h|days?)"')
# … or whose unit is its key's declared one (part.json `settings`; TIME_UNITS below).
SLIDER_KEY = re.compile(r'\bDriftSlider\s*\{[^\n]*\bkey:\s*"(\w+)"')


def declared_time_keys(f):
    """The keys of the part beside `f` (parts/<id>/…) whose declared unit is a time."""
    meta = f.parent / "part.json" if f.is_relative_to(PARTS) else None
    if not meta or not meta.is_file():
        return set()
    try:
        settings = json.loads(read_text(meta)).get("settings", {})
    except ValueError:
        return set()
    return {k for k, d in settings.items() if isinstance(d, dict) and d.get("unit") in TIME_UNITS}


def lint_time_sliders():
    before = common.fails
    files = 0
    for f in repo_files(PARTS) + repo_files(SURFACES):
        if f.suffix != ".qml" or f.is_symlink():
            continue
        files += 1
        lines = read_text(f).splitlines()
        timed = declared_time_keys(f)
        hits = {i: "a time on a slider; give it presets (DriftSegments, DriftSelect), or mark it "
                   "`// slider-exempt: <why>`" for i, l in enumerate(lines)
                if TIME_SLIDER.search(l) or ((m := SLIDER_KEY.search(l)) and m.group(1) in timed)}
        report_exempt(f, lines, "slider", hits)
    if common.fails == before:
        report("ok", f"time sliders: {files} QML files in parts/ and surfaces/ give times presets")


# A default written again in code: `conf.key || 3`, `Number(conf.key) || 3`. conf (DS.read)
# already carries the default of defaults.js, typed; a second one drifts from it.
DEFAULT_AGAIN = re.compile(r"\bconf\.\w+\)*\s*\|\|\s*(-?\d|\"|'|true\b|false\b|\[|\{)")
# … and its ternary form: `conf.low > 0 ? conf.low : 20`.
DEFAULT_TERNARY = re.compile(r"\bconf\??\.(\w+)\s*(?:(?:[<>]=?|[!=]==?)\s*[^?:;()]+?)?\s*\?\s*conf\??\.\1\s*:\s*"
                             r"(-?\d|\"|'|true\b|false\b|\[|\{)")


def lint_default_again():
    before = common.fails
    files = 0
    for f in repo_files(SURFACES) + repo_files(PARTS) + repo_files(KIT):
        if f.suffix not in (".qml", ".js") or f.is_symlink():
            continue
        files += 1
        for i, l in enumerate(read_text(f).splitlines()):
            if DEFAULT_AGAIN.search(l):
                report("FAIL", f"{rel(f)}:{i + 1}: a default written again after `||`; conf already has the one in "
                               "defaults.js, typed: clamp it, or change defaults.js")
            elif DEFAULT_TERNARY.search(l) and not l.lstrip().startswith("//"):
                report("FAIL", f"{rel(f)}:{i + 1}: a default written again in `conf.x … ? conf.x : <value>`; conf already "
                               "has the one in defaults.js, typed: clamp it, or change defaults.js")
    if common.fails == before:
        report("ok", f"defaults: {files} QML and JS files take each default from defaults.js only")

# A default written again after `??`: `conf.key ?? 3`, or another part's store read raw,
# `DriftSettings.store("driftHypr").blur ?? 2`. DS.read(<store>, <that part's defaults.js>) gives
# the one default, typed.
DEFAULT_COALESCE = re.compile(r"(?:\bconf\??\.\w+|\bstore\(\s*[\"']\w+[\"']\s*\)\??\.\w+)\)*\s*\?\?\s*"
                              r"(-?\d|\"|'|true\b|false\b|\[|\{)")


def default_coalesce_hits(lines):
    """{line index: message} of the `??` default rule."""
    return {i: "a default written again after `??`; read the store with DS.read(<store>, <its part's defaults.js>), "
               "which has the one default, typed"
            for i, l in enumerate(lines) if not l.lstrip().startswith("//") and DEFAULT_COALESCE.search(l)}


# A monitor name of its own (STANDARDS rule 5): outside the kit the focused monitor comes
# from HyprMonitors (`focused`), ShowOn or hypr.js `focused(Hyprland.focusedMonitor?.name, monitors)`,
# never `Hyprland.focusedMonitor?.name` alone, and no first screen of its own as a fallback
# (`screens[0]`, `screens.slice(0, 1)`): monitors.js `fallbackScreen(Quickshell.screens)`.
MONITOR_RAW = re.compile(r"(?<!focused\()\bHyprland\.focusedMonitor\??\.name\b|\bQuickshell\.screens\[\s*\d+\s*\]"
                         r"|\bscreens\.slice\(\s*0\s*,\s*1\s*\)")
# A Hyprland query names its service itself (HyprQuery's `tag`, drift-<surface>): no tag of its own.
HYPR_TAG = re.compile(r"^\s*tag:\s*[\"']")


def monitor_hits(lines):
    """{line index: message} of the monitor rule, exemptions not applied."""
    return {i: "a monitor name of its own: the focused monitor comes from HyprMonitors (`focused`), ShowOn or "
               "hypr.js `focused(Hyprland.focusedMonitor?.name, monitors)` (STANDARDS rule 5), or mark it "
               "`// monitor-exempt: <why>`; the first screen as a fallback is monitors.js `fallbackScreen(Quickshell.screens)`"
            for i, l in enumerate(lines) if not l.lstrip().startswith("//") and MONITOR_RAW.search(l)}


def hypr_tag_hits(lines):
    """{line index: message} of HyprQuery / HyprMonitors tags written by hand."""
    return {i: "a tag of its own: a Hyprland query is tagged with its service (drift-<surface>) by HyprQuery itself"
            for i, l in enumerate(lines) if HYPR_TAG.search(l)}


def lint_monitors():
    before = common.fails
    files = 0
    for f in repo_files(SURFACES) + repo_files(PARTS):
        # A test picks its monitor itself (the first one of its headless compositor).
        if f.suffix not in (".qml", ".js") or f.is_symlink() or "tests" in f.relative_to(REPO).parts:
            continue
        files += 1
        lines = read_text(f).splitlines()
        report_exempt(f, lines, "monitor", monitor_hits(lines))
        for i, msg in hypr_tag_hits(lines).items():
            report("fail", f"{f.relative_to(REPO)}:{i + 1}: {msg}")
    if common.fails == before:
        report("ok", f"monitors: {files} QML and JS files outside the kit take the focused monitor from HyprMonitors or ShowOn")


def lint_default_coalesce():
    before = common.fails
    files = 0
    for f in repo_files(SURFACES) + repo_files(PARTS) + repo_files(KIT):
        if f.suffix not in (".qml", ".js") or f.is_symlink():
            continue
        files += 1
        for i, msg in default_coalesce_hits(read_text(f).splitlines()).items():
            report("FAIL", f"{rel(f)}:{i + 1}: {msg}")
    if common.fails == before:
        report("ok", f"defaults: {files} QML and JS files write no default after `??` on a settings read")


# A watched file read again with FileView.reload(): reload() replaces the watcher, so a
# change that lands during the read is lost. LiveFile (kit/qs) reads each change afresh.
RELOAD_ON_CHANGE = re.compile(r"onFileChanged:\s*(\w+\.)?reload\(\)")
# A file watched outside LiveFile: a FileView of its own with `watchChanges`, or one a Timer
# reads again with reload() (a poll where a watch tells). /proc and /sys cannot be watched.
WATCHES = re.compile(r"^\s*watchChanges:\s*true\b")
UNWATCHABLE = re.compile(r'"/(?:proc|sys)/')


def live_file_hits(lines):
    """{line index: message} of the live-file rule, exemptions not applied."""
    stacks, ends = qml_blocks(lines)
    hits = {}
    views = {}
    for i, l in enumerate(lines):
        if re.match(r"\s*(?:readonly\s+property\s+\w+\s+\w+:\s*)?FileView\s*\{", l):
            body = "\n".join(lines[i:ends.get(i, i) + 1])
            ident = re.search(r"\bid:\s*(\w+)", body)
            if ident:
                views[ident.group(1)] = bool(UNWATCHABLE.search(body))
    for i, l in enumerate(lines):
        if l.lstrip().startswith("//"):
            continue
        if RELOAD_ON_CHANGE.search(l):
            hits[i] = ("a watched file read again with reload(), which drops a change that lands meanwhile; "
                       "use LiveFile (kit/qs), or mark it `// live-exempt: <why>`")
        elif WATCHES.match(l) and stacks[i] and re.match(r"\s*(?:readonly\s+property\s+\w+\s+\w+:\s*)?FileView\b", lines[stacks[i][-1]]):
            hits[i] = "a FileView that watches its file itself; use LiveFile (kit/qs), or mark it `// live-exempt: <why>`"
        else:
            m = re.search(r"\b(\w+)\.reload\(\)", l)
            if m and m.group(1) in views and not views[m.group(1)] and any(re.match(r"\s*Timer\s*\{", lines[k]) for k in stacks[i]):
                hits[i] = ("a file polled with reload() from a Timer; LiveFile (kit/qs) tells when it changes, "
                           "or mark it `// live-exempt: <why>`")
    return hits


# One look each for hover, focus and selection (STANDARDS rule 2): a colour, border or
# opacity that reads the pointer or the focus itself is a state of its own. The kit's state items
# draw them (StateLayer, FocusRing, PickRing, `Colours.fill(…)` / `Ui.fill(…)`); a ring is
# `Sizes.ringWidth` wide.
STATE_WORDS = re.compile(r"\b(?:activeFocus|containsMouse|hovered|pressed)\b")
STATE_BINDING = re.compile(r"^(\s*)(color|opacity|border\.\w+)\s*:(.*)$")
STATE_ITEMS = {"kit/qs/StateLayer.qml", "kit/qs/FocusRing.qml", "kit/qs/PickRing.qml"}


def strip_fill_calls(expr):
    """The expression without the arguments of each Colours.fill(…) / Ui.fill(…) call."""
    out, i = "", 0
    for m in re.finditer(r"\b(?:Colours|Ui)\.fill\(", expr):
        if m.start() < i:
            continue
        out += expr[i:m.end()]
        depth, j = 1, m.end()
        while j < len(expr) and depth:
            depth += {"(": 1, ")": -1}.get(expr[j], 0)
            j += 1
        out += ")"
        i = j
    return out + expr[i:]


def state_hits(lines):
    """{line index: message} of the state rule, exemptions not applied."""
    stacks, ends = qml_blocks(lines)
    hits = {}
    for i, l in enumerate(lines):
        m = STATE_BINDING.match(l)
        if not m or l.lstrip().startswith("//"):
            continue
        # The binding and the lines that continue it (deeper, not a binding of their own).
        expr, j = m.group(3), i + 1
        while j < len(lines) and len(lines[j]) - len(lines[j].lstrip()) > len(m.group(1)) and lines[j].strip() \
                and not re.match(r"\s*[\w.]+\s*:", lines[j]):
            expr += " " + lines[j].strip()
            j += 1
        expr = re.sub(r"//.*$", "", expr)
        if STATE_WORDS.search(strip_fill_calls(expr)):
            hits[i] = (f"a {m.group(2)} that reads hover, press or focus itself: hover and press are `Colours.fill(…)` "
                       "or a StateLayer, focus the FocusRing (STANDARDS rule 2), or mark it `// state-exempt: <why>`")
    for i, l in enumerate(lines):
        if re.match(r"\s*border\.color:\s*(?:Colours|Ui)\.ring\b", l) and stacks[i]:
            k = stacks[i][-1]
            for j in range(k, ends.get(k, k) + 1):
                if stacks[j] and stacks[j][-1] == k and re.match(r"\s*border\.width:.*(?<![\w.])(?:[1-9]\d*(?:\.\d+)?|0?\.\d*[1-9])\b", lines[j]):
                    hits[j] = "a ring of its own width: a ring is `Sizes.ringWidth` (STANDARDS rule 2), or mark it `// state-exempt: <why>`"
    return hits


def lint_states():
    before = common.fails
    files = 0
    for f in repo_files(SURFACES) + repo_files(PARTS) + repo_files(KIT):
        if f.suffix != ".qml" or f.is_symlink() or rel(f) in STATE_ITEMS:
            continue
        files += 1
        lines = read_text(f).splitlines()
        report_exempt(f, lines, "state", state_hits(lines))
    if common.fails == before:
        report("ok", f"states: {files} QML files show hover, press and focus through the kit's state items")


# Rows by data (STANDARDS rule 3): a Repeater, ListView or GridView over data that
# changes takes a KeyedModel or a ListModel; over a plain array every delegate is rebuilt on each
# change (and an animation in it starts over). A literal, a count and a constant of the file or of a
# JS module (`C.KINDS`) need nothing. In the kit and the settings app (the settings pages too) only a
# view whose delegate animates is held to it: the kit's views take their caller's model, the pages
# show settings that change only by a click there.
VIEW_OPEN = re.compile(r"^\s*(?:\w+:\s*)?(?:Repeater|ListView|GridView)\s*\{")
ANIMATED_ITEM = re.compile(r"(?<![\w.])(?:Appear|DriftReveal|Fold)\s*\{")
KEYED_TYPE = re.compile(r"\b(?:KeyedModel|ListModel)\s*\{[^{}]*?\bid:\s*(\w+)|\bproperty\s+(?:KeyedModel|ListModel)\s+(\w+)", re.S)


def keyed_model_names():
    """{QML type name: names that hold a KeyedModel or a ListModel in its file (ids, typed properties)}."""
    names = {}
    for f in repo_files(SURFACES) + repo_files(PARTS) + repo_files(KIT):
        if f.suffix == ".qml" and not f.is_symlink():
            names.setdefault(f.stem, set()).update(a or b for a, b in KEYED_TYPE.findall(read_text(f)))
    return names


def keyed_model(model, own, keyed):
    """Whether `model` names a keyed model: one of this file's (`x`, `root.x`), or a singleton's
    (`Notifs.popups`)."""
    if re.match(r"(?:KeyedModel|ListModel)\s*\{", model):
        return True
    if not re.fullmatch(r"[\w.]+", model):
        return False
    parts = model.split(".")
    if len(parts) == 2 and parts[0][:1].isupper():
        return parts[1] in keyed.get(parts[0], set())
    return parts[-1] in own


FIXED_MODEL = re.compile(r"\d+|\[.*\]|\[|[\w.?]*\.length|Math\.(?:min|max)\(.*\)"
                         r"|[A-Z]\w*\.[A-Z][A-Z\d_]*(?:\.filter\(.*\))?")
FILE_CONSTANT = re.compile(r"^\s*(?:readonly\s+property\s+\w+\s+(\w+)\s*:\s*[\[\d]|(?:readonly\s+)?property\s+int\s+(\w+)\b)", re.M)


def fixed_model(model, constants, modules):
    """Whether `model` cannot change: a literal (an array, a number), a count, a constant of the file
    (`readonly property var kinds: [`, also as `root.kinds`), a count of it (`property int cols`) or a value of a JS module (`C.KINDS`,
    `Layout.zones`, filtered or not: a binding does not follow a module's variables)."""
    if FIXED_MODEL.fullmatch(model):
        return True
    m = re.fullmatch(r"(\w+)\.\w+(\.filter\(.*\))?", model)
    if m and m.group(1) in modules:
        return True
    return bool(re.fullmatch(r"[\w.]+", model)) and model.split(".")[-1] in constants


def model_hits(lines, keyed, every=True):
    """{line index: message} of the rows-by-data rule, exemptions not applied. `every`: each view
    over data that changes; else only those whose rows animate."""
    stacks, ends = qml_blocks(lines)
    text = "\n".join(lines)
    own = {a or b for a, b in KEYED_TYPE.findall(text)}
    constants = {a or b for a, b in FILE_CONSTANT.findall(text)}
    modules = set(re.findall(r'^import\s+"[^"]+\.m?js"\s+as\s+(\w+)', text, re.M))
    views = [i for i, l in enumerate(lines) if VIEW_OPEN.match(l)]
    hits = {}
    for i in views:
        end = ends.get(i, i)
        # An animated item whose nearest view is this one (not a view nested in its delegate).
        animated = any(ANIMATED_ITEM.search(re.sub(r"//.*$", "", lines[j]))
                       and next((k for k in reversed(stacks[j] + [j]) if k in views), None) == i
                       for j in range(i, end + 1))
        if not animated and not every:
            continue
        # Its own `model:` (on a line of its own, or on the opening line: `Repeater { model: x; … }`).
        model = next((m.group(1) for j in range(i, end + 1) if j == i or (stacks[j] and stacks[j][-1] == i)
                      for m in [re.search(r"(?:^\s*|[{;]\s*)model:\s*(.*?)\s*(?:;|//|$)", lines[j])] if m), "")
        if not model or keyed_model(model, own, keyed):
            continue
        if animated:
            hits[i] = ("a list whose rows animate over a plain array: every row is built again on each change; "
                       "take a KeyedModel (kit/qs) or a ListModel, or mark it `// model-exempt: <why>`")
        elif not fixed_model(model, constants, modules):
            hits[i] = (f"a list over data that changes (`{model[:60]}`) on a plain array: every row is built again "
                       "on each change; take a KeyedModel (kit/qs) or a ListModel, or mark it `// model-exempt: <why>` "
                       "(STANDARDS rule 3)")
    return hits


def lint_models():
    before = common.fails
    keyed = keyed_model_names()
    files = 0
    for f in repo_files(SURFACES) + repo_files(PARTS) + repo_files(KIT):
        if f.suffix != ".qml" or f.is_symlink():
            continue
        files += 1
        lines = read_text(f).splitlines()
        every = not (f.is_relative_to(KIT) or f.is_relative_to(SURFACES / "settings") or f.stem.startswith("Settings"))
        report_exempt(f, lines, "model", model_hits(lines, keyed, every))
    if common.fails == before:
        report("ok", f"rows by data: {files} QML files key the lists over data that changes")


# Every window that opens and closes builds on SurfaceState or OverlayOwner (STANDARDS rule 4):
# one in the window's own file, or in a file that loads it (`LauncherWindow { … }`),
# in code (a comment does not count, nor a file beside it unless it loads it: a <Name>State.qml whose
# root is the SurfaceState); kit/qs/Overlay.qml is that window itself.
WINDOW_OPEN = re.compile(r"^(?!\s*//).*?\b(?:PanelWindow|FloatingWindow|PopupWindow|WlSessionLock)\s*\{")
WINDOW_OWNER = re.compile(r"^(?!\s*//)[^/]*?\b(?:SurfaceState|OverlayOwner)\b", re.M)
STATE_ROOT = re.compile(r"^(?:SurfaceState|OverlayOwner)\s*\{", re.M)


def window_hits(f, texts):
    """{line index: message} of the window rule for file `f`, exemptions not applied; `texts` maps
    every QML file to its text (the files that may load it)."""
    lines = texts[f].splitlines()
    loads = re.compile(rf"(?<![\w.]){re.escape(f.stem)}\s*\{{")
    # A surface's own <Name>State.qml beside it, whose root is the SurfaceState, counts as one.
    states = [g.stem for g, t in texts.items() if g.parent == f.parent and g != f and STATE_ROOT.search(t)]

    def owns(t):
        return WINDOW_OWNER.search(t) or any(re.search(rf"^(?!\s*//)[^/]*?\b{re.escape(st)}\s*\{{", t, re.M) for st in states)
    if owns(texts[f]) or any(g != f and g.parent == f.parent and loads.search(t) and owns(t) for g, t in texts.items()) \
            or any(g != f and loads.search(t) and WINDOW_OWNER.search(t) for g, t in texts.items()):
        return {}
    return {i: "a window on no SurfaceState or OverlayOwner (kit/qs) in its file or in the file that loads it: no guard "
               "for a panel that never finished, nothing when its monitor goes; build on one, or mark it "
               "`// window-exempt: <why>`"
            for i, l in enumerate(lines) if WINDOW_OPEN.match(l)}


def lint_windows():
    before = common.fails
    qml = [f for f in repo_files(SURFACES) + repo_files(PARTS) + repo_files(KIT) if f.suffix == ".qml" and not f.is_symlink()]
    texts = {f: read_text(f) for f in qml}
    files = 0
    for f, text in texts.items():
        lines = text.splitlines()
        if f == KIT / "qs/Overlay.qml" or not any(WINDOW_OPEN.match(l) for l in lines):
            continue
        files += 1
        report_exempt(f, lines, "window", window_hits(f, texts))
    if common.fails == before:
        report("ok", f"windows: {files} QML files with a window build it on SurfaceState or OverlayOwner or say why not")


def lint_live_files():
    before = common.fails
    files = 0
    for f in repo_files(SURFACES) + repo_files(PARTS) + repo_files(KIT) + repo_files(EXAMPLES):
        if f.suffix != ".qml" or f.is_symlink():
            continue
        files += 1
        if f == KIT / "qs/LiveFile.qml":
            continue
        lines = read_text(f).splitlines()
        report_exempt(f, lines, "live", live_file_hits(lines))
    if common.fails == before:
        report("ok", f"live files: {files} QML files watch a file only through LiveFile or say why not")


def lint_controls():
    before = common.fails
    files = 0
    for f in repo_files(SURFACES) + repo_files(PARTS) + repo_files(KIT):
        if f.suffix != ".qml" or f.is_symlink():
            continue
        files += 1
        for i, l in enumerate(read_text(f).splitlines()):
            for pat, owner, what in CONTROLS:
                if f != owner and pat.search(l):
                    report("FAIL", f"{rel(f)}:{i + 1}: {what}")
    # A list or page that can be longer than its window has the shared scrollbar beside it.
    for f in repo_files(SURFACES) + repo_files(PARTS):
        if f.suffix != ".qml" or f.is_symlink():
            continue
        text = read_text(f)
        lines = text.splitlines()
        hits = {}
        for i, l in enumerate(lines):
            if not SCROLLABLE.search(l):
                continue
            ident = next((m.group(1) for m in (re.match(r"\s*id:\s*(\w+)", x) for x in lines[i + 1:i + 4]) if m), None)
            if not ident or not re.search(r"flickable:\s*" + ident + r"\b", text):
                hits[i] = ("a scrollable without the shared scrollbar; put `DriftScrollBar { flickable: <its id> }` "
                           "(kit/, `slim` in a surface) beside it, or mark it `// scroll-exempt: <why>`")
        report_exempt(f, lines, "scroll", hits)
    if common.fails == before:
        report("ok", f"controls: {files} QML files in surfaces/, parts/, kit/ draw no text field of their own, every scrollable outside the kit has the shared scrollbar")


# A settings key for a time says its unit (docs/STANDARDS-SETTINGS.md → Naming settings keys): a slider
# with `unit: "min"` or segments labelled "5 min" whose values are seconds store a number whose name
# has to say which. The stored unit comes from the slider's unit, or from the labels against the values.
TIME_UNITS = {"ms": 0.001, "s": 1, "sec": 1, "min": 60, "h": 3600, "days": 86400, "day": 86400}
TIME_SUFFIX = {0.001: "Ms", 1: "Seconds", 60: "Minutes", 3600: "Hours", 86400: "Days"}
SETTINGS_ROW = re.compile(r"\b(DriftSlider|DriftSegments)\s*\{")
OPTION = re.compile(r'\{\s*label:\s*"(\d+(?:\.\d+)?) (ms|s|sec|min|h|days?)"\s*,\s*value:\s*(-?\d+(?:\.\d+)?)\s*\}')


def stored_time_unit(row, text):
    """The suffix a row's key needs (Ms, Seconds, …), or None: not a time, or labels that disagree."""
    m = re.search(r'\bunit:\s*"([^"]*)"', row)
    if m:
        f = TIME_UNITS.get(m.group(1))
        return TIME_SUFFIX.get(f) if f else None
    opts = re.search(r"\boptions:\s*(\[.*?\]|page\.(\w+))", row, re.S)
    if not opts:
        return None
    body = opts.group(1)
    if opts.group(2):
        prop = re.search(r"property var " + opts.group(2) + r":\s*(\[.*?\])\s*$", text, re.M | re.S)
        body = prop.group(1) if prop else ""
    factors = {round(float(n) * TIME_UNITS[u] / float(v), 6) for n, u, v in OPTION.findall(body) if float(v) != 0}
    return TIME_SUFFIX.get(factors.pop()) if len(factors) == 1 else None


def time_key_problems(text):
    """[(line, key, suffix)] for the rows of a Settings.qml whose time key lacks its unit."""
    out = []
    lines = text.splitlines()
    for i, l in enumerate(lines):
        if not SETTINGS_ROW.search(l):
            continue
        row = text_block(lines, i)
        key = re.search(r'\bkey:\s*"(\w+)"', row)
        suffix = stored_time_unit(row, text)
        if key and suffix and not key.group(1).endswith(suffix):
            out.append((i + 1, key.group(1), suffix))
    return out


def declared_time_problems(settings):
    """[(key, suffix)] for the declared keys (part.json `settings`) whose unit, or whose option
    labels against their values, say a time the key's name does not."""
    out = []
    for key, d in settings.items():
        if not isinstance(d, dict):
            continue
        if d.get("unit") in TIME_UNITS:
            suffix = TIME_SUFFIX.get(TIME_UNITS[d["unit"]])
        elif isinstance(d.get("options"), list):
            body = ", ".join(f'{{ label: {json.dumps(str(o.get("label")))}, value: {json.dumps(o.get("value"))} }}' for o in d["options"] if isinstance(o, dict))
            factors = {round(float(n) * TIME_UNITS[u] / float(v), 6) for n, u, v in OPTION.findall(body) if float(v) != 0}
            suffix = TIME_SUFFIX.get(factors.pop()) if len(factors) == 1 else None
        else:
            suffix = None
        if suffix and not key.endswith(suffix):
            out.append((key, suffix))
    return out


def lint_time_keys():
    before = common.fails
    rows = 0
    why = "the key says its unit (`…{0}`, docs/STANDARDS-SETTINGS.md → Naming settings keys) with a part.json migration from the old name"
    for f in sorted(PARTS.glob("*/Settings.qml")):
        text = read_text(f)
        rows += len(SETTINGS_ROW.findall(text))
        for line, key, suffix in time_key_problems(text):
            report("FAIL", f"{rel(f)}:{line}: `{key}` stores a time in {suffix.lower()}; " + why.format(suffix))
    for meta in sorted(PARTS.glob("*/part.json")):
        try:
            settings = json.loads(read_text(meta)).get("settings", {})
        except ValueError:
            continue
        for key, suffix in declared_time_problems(settings if isinstance(settings, dict) else {}):
            report("FAIL", f"{rel(meta)}: `{key}` stores a time in {suffix.lower()} (its declaration); " + why.format(suffix))
    if common.fails == before:
        report("ok", f"time keys: every slider and segment row of {rows} with a time says its unit in the key")


# A part that needs another part says so: part.json `uses` lists every part whose folder one
# of its files imports and every part whose store it reads (a surface counts for the part that
# runs it; a bar widget's `import qs.<folder>` is the bar's own folder). The core is everyone's.
PART_IMPORT = [re.compile(r'import\s+"(?:\.\./)+(?:parts/)?(\w+)(?:/|")'), re.compile(r'import\s+"(?:\.\./)*parts/(\w+)'),
               re.compile(r'\.import\s+"(?:\.\./)+(?:parts/)?(\w+)/'), re.compile(r"\bqs\.parts\.(\w+)")]
STORE_READ = re.compile(r'\bstore\("(drift\w+)"\)')
HOST_IMPORT = re.compile(r"^import\s+qs\.(\w+)\s*$", re.M)


# A path into another part's folder: its state, config or cache folder by the part's id
# (`Paths.state + "/updates/…"`, `StateDir { part: "bar" }`), or the runtime folder of a helper
# the part ships (`RuntimeDir { name: "record" }` is drift-record's).
PART_FOLDER = re.compile(r'Paths\.(?:state|config|cache)\s*\+\s*"/(\w+)/|\bStateDir\s*\{[^}]*?\bpart:\s*"(\w+)"', re.S)
RUNTIME_FOLDER = re.compile(r'\bRuntimeDir\s*\{[^}]*?\bname:\s*"([\w-]+)"', re.S)
# A kit service that reads what one part's helper writes counts as a use of that part.
SERVICE_PART = {"StreamingStatus": "streaming"}
SERVICE_READ = re.compile(r"\b(" + "|".join(SERVICE_PART) + r")\.\w")


def helper_owners(parts):
    """{helper name: part id} for the programs a part ships (`files`, `helpers`)."""
    owners = {}
    for p in parts.values():
        for name in list(p.get("files", {})) + list(p.get("helpers", [])):
            owners.setdefault(Path(name).name, p["id"])
    return owners


def part_uses_found(reg):
    """{part id: {used part id: first file:line}} from the files as they are."""
    parts = {p["id"]: p for p in all_parts(reg)}
    helpers = helper_owners(parts)
    store_of = {p["store"]: p["id"] for p in parts.values() if p.get("store")}
    surface_of = {}
    for p in parts.values():
        if p.get("qs"):
            surface_of.setdefault(p["qs"], p["id"])
    core = {p["id"] for p in parts.values() if p["kind"] == "core"}
    found = {}
    files = [(f, f.relative_to(PARTS).parts[0]) for f in PARTS.rglob("*") if f.suffix in (".qml", ".js")]
    files += [(f, surface_of.get(f.relative_to(SURFACES).parts[0])) for f in SURFACES.rglob("*") if f.suffix in (".qml", ".js")]
    for f, owner in sorted(files):
        if owner not in parts or any(x.is_symlink() for x in (f, *f.parents)):
            continue
        text = read_text(f)
        hits = []
        for rx in PART_IMPORT:
            hits += [(m.start(), m.group(1)) for m in rx.finditer(text)]
        hits += [(m.start(), store_of.get(m.group(1))) for m in STORE_READ.finditer(text)]
        hits += [(m.start(), m.group(1) or m.group(2)) for m in PART_FOLDER.finditer(text)]
        hits += [(m.start(), helpers.get("drift-" + m.group(1))) for m in RUNTIME_FOLDER.finditer(text)]
        hits += [(m.start(), SERVICE_PART[m.group(1)]) for m in SERVICE_READ.finditer(text)]
        if parts[owner]["kind"] == "widget" and f.is_relative_to(PARTS):
            hits += [(m.start(), "bar") for m in HOST_IMPORT.finditer(text) if m.group(1) != "kit"]
        for at, used in sorted(hits):
            if used in parts and used != owner and used not in core:
                found.setdefault(owner, {}).setdefault(used, f"{rel(f)}:{text.count(chr(10), 0, at) + 1}")
    return found


def part_uses_problems(reg):
    """[(part id, problem)]: a use not in part.json `uses`, a `uses` entry that names no part."""
    parts = {p["id"]: p for p in all_parts(reg)}
    out = []
    for owner, used in sorted(part_uses_found(reg).items()):
        declared = set(parts[owner].get("uses", []))
        for u, where in sorted(used.items()):
            if u not in declared:
                out.append((owner, f"{where} uses the part `{u}`; list it in parts/{owner}/part.json `uses`"))
    for p in parts.values():
        for u in p.get("uses", []):
            if u not in parts:
                out.append((p["id"], f"parts/{p['id']}/part.json `uses` names `{u}`, which is no part"))
            elif u == p["id"]:
                out.append((p["id"], f"parts/{p['id']}/part.json `uses` names the part itself"))
    return out


def lint_part_uses(reg):
    before = common.fails
    for _owner, problem in part_uses_problems(reg):
        report("FAIL", problem)
    if common.fails == before:
        n = sum(len(p.get("uses", [])) for p in all_parts(reg))
        report("ok", f"part uses: every import of another part's folder and every other part's store a part reads is in its part.json `uses` ({n})")


# A Text without textFormat is AutoText: a window title, file name or app label that looks like
# markup is drawn as markup. Every Text outside the kit says how it reads its text.
# A Text item anywhere on a line, also after `delegate:`, `sourceComponent:` or `contentItem:`;
# not BarText, TextInput or a comment.
TEXT_ITEM = re.compile(r"^(?!\s*//).*?(?<![\w.])Text\s*\{")


def text_block(lines, i):
    depth, out = 0, []
    for line in lines[i:]:
        depth += line.count("{") - line.count("}")
        out.append(line)
        if depth <= 0:
            break
    return "\n".join(out)


# Every way to be excused, counted per kind, against the numbers in bin/drift_lib/exemptions.json
#. A ratchet that only goes down: one more than kept fails; fewer warns until the kept
# number is lowered. Raising a number is done by hand, in the commit that adds the exemption, with
# the reason. Counted: each `<kind>-exempt` mark (a `-file` one as the lines of its file), the
# other marks below, part.json `exceptions` and `oneWay`, and the files lint's own lists let off.
EXEMPT_COUNTED = re.compile(r"(?://|#|--).*?\b([a-z]+)-exempt(-file)?\b")
OTHER_MARKS = {"popout-root": re.compile(r"//\s*popout-root:\s*\S"), "api": re.compile(r"//\s*api:\s*\S"),
               "stand-in": re.compile(r"^// Stand-in only:\s*\S")}
EXEMPT_SUFFIXES = {".qml", ".js", ".mjs", ".sh", ".lua", ".py"}
EXEMPTIONS_KEPT = Path(__file__).with_name("exemptions.json")


def exemption_counts(files):
    """{kind: number} over (path, text) pairs: `<kind>-exempt` marks (a `-file` mark counts the lines
    of its file) and the other marks; a line that names `<why>` or `<kind>` is a rule's own text."""
    counts = {}
    for _, text in files:
        lines = text.splitlines()
        for l in lines:
            if "<why>" in l or "<kind>" in l:
                continue
            m = EXEMPT_COUNTED.search(l)
            if m:
                counts[m.group(1)] = counts.get(m.group(1), 0) + (len(lines) if m.group(2) else 1)
            for kind, mark in OTHER_MARKS.items():
                if mark.search(l):
                    counts[kind] = counts.get(kind, 0) + 1
    return dict(sorted(counts.items()))


def exemption_label(kind):
    return {"popout-root": "`// popout-root:` marks", "api": "`// api:` marks", "stand-in": "`// Stand-in only:` lines",
            "widget-exception": "part.json `exceptions`", "one-way": "part.json `oneWay`",
            "old-words-allowed": "files OLD_WORDS_ALLOWED lets off", "time-format-allowed": "files TIME_FORMAT_ALLOWED lets off"
            }.get(kind, f"`{kind}-exempt`")


def exemption_problems(counts, kept):
    """[(level, message)] of the counts against the kept numbers."""
    out = []
    for kind in sorted(set(counts) | set(kept)):
        have, keep = counts.get(kind, 0), kept.get(kind, 0)
        if have > keep:
            out.append(("FAIL", f"{have} {exemption_label(kind)}, {keep} kept in bin/drift_lib/exemptions.json: use the token or "
                                "the kit item, or (with the reason in the commit) raise the kept number"))
        elif have < keep:
            out.append(("WARN", f"{have} {exemption_label(kind)}, {keep} kept in bin/drift_lib/exemptions.json: lower the kept number to {have}"))
    return out


def repo_exemption_counts(reg):
    """{kind: number} of every way to be excused in the repo."""
    files = []
    for f in repo_files(REPO):
        r = f.relative_to(REPO).as_posix()
        if f.suffix not in EXEMPT_SUFFIXES or f.is_symlink() or r.startswith(("docs/", "tests/unit/", "tests/selftest.py")) or r.startswith("bin/drift_lib/lint"):
            continue
        files.append((f, read_text(f, errors="replace")))
    counts = exemption_counts(files)
    parts = all_parts(reg)
    counts.update({k: n for k, n in {
        "widget-exception": sum(len(p.get("exceptions", {})) for p in parts),
        "one-way": sum(1 for p in parts if p.get("oneWay")),
        "old-words-allowed": len(OLD_WORDS_ALLOWED),
        "time-format-allowed": len(TIME_FORMAT_ALLOWED)}.items() if n})
    return dict(sorted(counts.items()))


def lint_exemptions(reg):
    before = common.fails
    counts = repo_exemption_counts(reg)
    kept, err = load_json(EXEMPTIONS_KEPT)
    if kept is None:
        report("FAIL", f"{rel(EXEMPTIONS_KEPT)}: {err}")
        return
    for level, msg in exemption_problems(counts, kept):
        report(level, msg)
    if common.fails == before:
        report("ok", "exemptions: " + ", ".join(f"{n} {k}" for k, n in counts.items()) + " (never more than bin/drift_lib/exemptions.json)")


def lint_text_format():
    before = common.fails
    texts = 0
    for f in repo_files(SURFACES) + repo_files(PARTS) + repo_files(TEMPLATES) + repo_files(EXAMPLES):
        if f.suffix != ".qml" or f.is_symlink():
            continue
        lines = read_text(f).splitlines()
        for i, l in enumerate(lines):
            if not TEXT_ITEM.search(l):
                continue
            texts += 1
            if "textFormat" not in text_block(lines, i):
                report("FAIL", f"{rel(f)}:{i + 1}: a Text without textFormat draws markup in its text; say "
                               "`textFormat: Text.PlainText` (or StyledText where the file writes the markup itself)")
    if common.fails == before:
        report("ok", f"text format: {texts} Texts in surfaces/, parts/, templates/, examples/ say how they read their text")


# Things the kit owns: writing them again in a part fails, with where to get them instead.
KIT_OWNED = [
    (r"^\s*function (rrect|roundRect|fillRRect)\(", "kit/bar/draw.js (Draw.rrect, Draw.fillRRect)"),
    (r"^\s*function (bare|toplevelFor)\(", "AppLookup.bare / AppLookup.toplevelFor"),
    (r'hyprctl -j|"hyprctl", "-j"', "HyprQuery (kit/qs) and kit/qs/hypr.js"),
    (r'"/proc/net/dev"|"nethogs"', "the Traffic service (kit/services; modules: [\"apps\"] for nethogs)"),
    (r'celestrak\.org/NORAD', "the IssOrbit service (kit/services)"),
    (r'"nvidia-smi"', "the SystemLoad service (kit/services; Procs with modules: [\"gpu\"] per process)"),
    (r"\.(lastIpcObject|hints)\b", "Plain.copy(holder, \"lastIpcObject\") (kit/qs/plain.js): Qt can crash on the value itself"),
    (r"Hyprland\.activeToplevel", "ActiveWindow.toplevel (kit/qs), null on an empty workspace"),
]
DUP_LINES = 10


def code_lines(f):
    out = []
    for i, l in enumerate(read_text(f, errors="ignore").splitlines()):
        t = re.sub(r"\s+", " ", l.strip())
        if len(t) < 4 or t in ("}", "{", "})", "];", "},") or t.startswith(("//", "import ", "#")):
            continue
        out.append((i + 1, t))
    return out


def lint_duplicates(reg):
    """STANDARDS.md: nothing a part needs is written twice; a second copy goes into the kit."""
    before = common.fails
    seen = {}
    files = 0
    for p in all_parts(reg):
        for f in part_files(p, (".qml", ".js")):
            if "/lib/" in str(f):
                continue
            files += 1
            text = read_text(f, errors="ignore")
            # The kit owns these; it is checked for copies of itself, not for using itself.
            for i, l in enumerate(text.splitlines() if not f.is_relative_to(KIT) else []):
                for pat, use in KIT_OWNED:
                    if re.search(pat, l):
                        report("FAIL", f"{rel(f)}:{i + 1}: the kit has this; use {use}")
            lines = code_lines(f)
            for k in range(len(lines) - DUP_LINES + 1):
                key = "\n".join(t for _, t in lines[k:k + DUP_LINES])
                seen.setdefault(key, {}).setdefault(f, lines[k][0])
    # The skeleton `drift new` puts into every part is shared on purpose.
    skeleton = set()
    for f in repo_files(TEMPLATES):
        if f.suffix in (".qml", ".js"):
            lines = code_lines(f)
            skeleton.update("\n".join(t for _, t in lines[k:k + DUP_LINES]) for k in range(len(lines) - DUP_LINES + 1))
    flagged = set()
    for key, where in seen.items():
        if len(where) < 2 or key in skeleton:
            continue
        pair = tuple(sorted(rel(f) for f in where))
        if pair in flagged:
            continue
        flagged.add(pair)
        spots = ", ".join(f"{rel(f)}:{n}" for f, n in sorted(where.items(), key=lambda x: rel(x[0])))
        report("FAIL", f"{DUP_LINES}+ identical lines in {spots}: move them into the kit")
    if common.fails == before:
        report("ok", f"no copies: {files} part files, nothing the kit owns written again, no {DUP_LINES}-line duplicates")


def repo_links(reg):
    """Every surface links the kit and the parts, nothing else; the core's own links."""
    want = {REPO / k: v for k, v in reg["core"].get("links", {}).items()}
    for p in all_parts(reg):
        if p.get("qs"):
            want.update({SURFACES / p["qs"] / k: f"../../{k}" for k in ("kit", "parts")})
    return want


def lint_links(reg):
    want = repo_links(reg)
    bad = [rel(l) for l, t in want.items() if not (l.is_symlink() and os.readlink(l) == t and l.exists())]
    dangling = [rel(l) for l in repo_files() if l.is_symlink() and not l.exists()]
    extra = [rel(l) for l in repo_files(SURFACES) if l.is_symlink() and l not in want and not any(x.is_symlink() for x in l.parents)]
    if bad or dangling:
        report("FAIL", "links in the repo missing, wrong or dangling: " + ", ".join(sorted(set(bad + dangling))))
    if extra:
        report("FAIL", "a surface links only kit and parts; take the rest through them: " + ", ".join(sorted(extra)))
    if not (bad or dangling or extra):
        report("ok", f"links in the repo: {len(want)} shared-code links in place, surfaces link only kit and parts")


def lint_json(reg):
    bad = []
    files = [f for p in all_parts(reg) for f in part_files(p, (".json",))]
    for f in files:
        j, err = load_json(f)
        if j is None:
            bad.append(f"{rel(f)} ({err})")
    if bad:
        report("FAIL", "JSON unreadable: " + "; ".join(bad))
    else:
        report("ok", f"{len(files)} JSON files parse")


def lint_deps(reg):
    """deps.json (docs/INSTALL.md): parses, and every entry names a check and a package
    for both distros, or the source recipe for what a distro has no package for. The parts name what
    they need (part.json `needs`): every name is an entry, every entry is needed by a part."""
    before = common.fails, common.warns
    data, err = load_json(REPO / "deps.json")
    if data is None:
        report("FAIL", f"deps.json: {err}")
        return
    # The shape of every entry: schemas/deps.schema.json. A part names its programs in its
    # part.json `needs`; an entry names no part (its `parts` would be an unknown key).
    shape = schema.problems(data, schema.load("deps"))
    if shape:
        report("FAIL", "deps.json (schemas/deps.schema.json): " + "; ".join(shape))
        return
    seen = set()
    for e in data["deps"]:
        name = e["id"]
        if name in seen:
            report("FAIL", f"deps.json: {name} listed twice")
        seen.add(name)
        if not e.get("arch") and not e.get("source"):
            report("FAIL", f"deps.json: {name}: no arch package and no source")
        if e.get("ubuntu") is None and not e.get("source"):
            report("FAIL", f"deps.json: {name}: not in apt and no `source` recipe")
        if e.get("source") and e["source"] not in data["sources"]:
            report("FAIL", f"deps.json: {name}: source {e['source']!r} is not in sources")
    # A recipe's pin is a field: its steps say {version} / {commit}, never the value itself.
    for sid, s in data["sources"].items():
        text = "\n".join(s["steps"])
        for key in ("version", "commit"):
            if s.get(key) and re.search(r"(?<![\w.])v?" + re.escape(s[key]) + r"(?![\w])", text):
                report("FAIL", f"deps.json: source {sid}: a step names its {key} {s[key]} literally; write {{{key}}}")
            if "{" + key + "}" in text and not s.get(key):
                report("FAIL", f"deps.json: source {sid}: a step uses {{{key}}} but the source has no `{key}`")
    # `drift deps --build` runs the recipes: it gives them `$tmp`, and a build installs its
    # build packages first, as a step, not in prose.
    for sid, s in data["sources"].items():
        if any("mktemp" in step for step in s["steps"]):
            report("FAIL", f"deps.json: source {sid}: a step makes its own folder (mktemp); use $tmp, `drift deps --build` sets it")
        installs = lambda step: re.search(r"\bapt(-get)? install\b", step)
        first = next((i for i, step in enumerate(s["steps"]) if not installs(step) and re.search(r"\b(cmake|cargo|python3 -m build)\b", step)), None)
        if first is not None and not any(installs(step) for step in s["steps"][:first]):
            report("FAIL", f"deps.json: source {sid}: it builds, but no step before installs its build packages (sudo apt-get install -y …)")
    # Who needs a program: the parts' `needs`, so a part's folder takes its own with it.
    for p in all_parts(reg):
        n = p.get("needs", [])
        if not (isinstance(n, list) and all(isinstance(x, str) for x in n)) or len(set(n)) != len(n):
            report("FAIL", f"parts/{p['id']}/part.json: needs is a list of deps.json ids, each once")
        w = p.get("needsWhen")
        if w is not None:
            keys = set((read_defaults(defaults_of(p))[0] or {}) if p.get("store") else {})
            if not (isinstance(w, dict) and w and p.get("needs") and set(w) <= keys):
                report("FAIL", f"parts/{p['id']}/part.json: needsWhen is {{setting: value}} of keys in its defaults.js, with needs")
    needed = deps.needed_by([p for p in all_parts(reg) if isinstance(p.get("needs", []), list)])
    optional = {e.get("id") for e in data.get("deps", []) if e.get("optional")}
    for n, pids in needed.items():
        if n not in seen:
            report("FAIL", f"parts/{pids[0]}/part.json: needs {n!r}, which deps.json does not have")
        elif n in optional:
            report("FAIL", f"parts/{pids[0]}/part.json: needs {n!r}, which deps.json marks optional (never installed: check for it where it is used)")
    for name in sorted(seen - set(needed) - optional):
        report("WARN", f"deps.json: {name}: no part needs it any more (a part's part.json `needs`); remove it or name it there")
    if (common.fails, common.warns) == before:
        report("ok", f"deps.json: {len(seen)} programs, each with an Arch and an Ubuntu answer and a part that needs it")


def qmlformat():
    """Qt 6's qmlformat only: Arch puts Qt 5's on PATH, and that one rejects Qt 6 syntax."""
    for tool in ("/usr/lib/qt6/bin/qmlformat", shutil.which("qmlformat6"), shutil.which("qmlformat")):
        if tool and os.path.exists(tool) and run([tool, "--version"], 10)[1].strip().startswith("qmlformat 6"):
            return tool
    return None


def lint_syntax(reg):
    tool = qmlformat()
    if not tool or os.environ.get("DRIFT_SKIP_SYNTAX"):
        report("ok", "QML syntax: skipped (" + ("no Qt 6 qmlformat here" if not tool else "DRIFT_SKIP_SYNTAX") + ")")
        return
    extra = [f for d in (TESTS / "qml",) for f in repo_files(d) if f.suffix == ".qml" and not any(x.is_symlink() for x in f.relative_to(REPO).parents if x != Path("."))]
    files = list(dict.fromkeys([f for p in all_parts(reg) for f in part_files(p, (".qml",))] + extra))
    # Without a terminal Qt logs to the journal: every expected failure (the self-test breaks a file
    # on purpose) would land there, and the error would be missing from `out`.
    env = {**os.environ, "QT_FORCE_STDERR_LOGGING": "1"}
    # One qmlformat per file, side by side: one after another they took most of the run.
    from concurrent.futures import ThreadPoolExecutor
    with ThreadPoolExecutor(max_workers=os.cpu_count() or 4) as pool:
        results = list(pool.map(lambda f: (f, *run([tool, str(f)], 20, env)), files))
    bad = []
    for f, code, out in results:
        if code != 0:
            first = out.strip().splitlines()[0] if out.strip() else f"exit {code}"
            bad.append(f"{rel(f)}: {first}")
    if bad:
        report("FAIL", "QML doesn't parse:\n      " + "\n      ".join(bad[:8]))
    else:
        report("ok", f"QML syntax: {len(files)} files parse")


def lint_docs(reg):
    """The generated parts of the docs match the code (docs.py), and DEVELOPING.md's Layout names
    every shared program in bin/ and every module of bin/drift_lib/."""
    bad = docs_problems(reg)
    for path, problem in bad:
        report("FAIL", f"{rel(path)}: {problem}")
    text = read_text(DEVDOC) if DEVDOC.is_file() else ""
    m = re.search(r"^## Layout\n(.*?)^## ", text, re.S | re.M)
    layout = m.group(1) if m else ""
    words = set(re.findall(r"[\w-]+", layout))
    progs = sorted(f.name for f in (REPO / "bin").iterdir() if f.is_file() and f.name.startswith("drift"))
    mods = sorted(f.stem for f in (REPO / "bin/drift_lib").glob("*.py") if f.stem != "__init__")
    missing = [p for p in progs if p not in words] + [f"drift_lib/{x}" for x in mods if x not in words]
    if DEVDOC.is_file() and missing:
        report("FAIL", f"{rel(DEVDOC)}: Layout does not name {', '.join(missing)}")
        bad.append(missing)
    if not bad:
        report("ok", "docs: parts table, part READMEs, Commands block, docs/INSTALL.md's units and the Layout match the code")


# Code that runs in any surface: the kit and the parts import no `qs.*` module; a part's Widget.qml
# runs in the Drift bar only and may take the bar's own folders.
HOST_FREE = ("services", "bar", "qs", "motion", "launch")
BAR_MODULES = r"qs(\.(bar|notifications))?\s*$"


def lint_host_free():
    bad = []
    files = sorted(KIT.glob("*.qml")) + [f for d in HOST_FREE for f in repo_files(KIT / d)] + repo_files(PARTS)
    for f in files:
        if f.suffix in (".qml", ".js") and not f.is_symlink():
            for i, l in enumerate(read_text(f).splitlines()):
                if re.match(r"\s*import\s+qs\b", l) and not (f.name == "Widget.qml" and f.is_relative_to(PARTS) and re.match(r"\s*import\s+" + BAR_MODULES, l)):
                    bad.append(f"{rel(f)}:{i + 1}")
    if bad:
        report("FAIL", "imports a qs.* module in host-free code; take it through `look` / kit/services: " + ", ".join(bad[:8]))
    else:
        report("ok", "host-free: parts/, the settings rows, " + ", ".join(f"kit/{d}" for d in HOST_FREE) + " import no qs.* module")


# A path that exists only on one machine (a test imported a worktree that was gone an hour
# later, and every run failed). Docs (*.md) may name worktrees; code and tests may not.
FILE_IMPORT = re.compile(r'^\s*import\s+"file:')
WORKTREE = ".claude/" + "worktrees"


def lint_machine_paths():
    code, out = run(["git", "-C", str(REPO), "ls-files"])
    if code != 0:
        return
    bad = []
    for name in out.splitlines():
        f = REPO / name
        if name.endswith(".md") or not f.is_file() or f.is_symlink():
            continue
        try:
            text = read_text(f)
        except (OSError, UnicodeDecodeError):
            continue
        for i, line in enumerate(text.splitlines()):
            if FILE_IMPORT.match(line):
                bad.append(f"{name}:{i + 1}: import \"file:…\" (import by a path relative to the file)")
            elif WORKTREE in line:
                bad.append(f"{name}:{i + 1}: names a worktree folder (" + WORKTREE + ")")
    for b in bad:
        report("FAIL", b)


# A Socket must not be closed or destroyed while it is still emitting (GOTCHAS): inside
# its own onError or onConnectedChanged a bare `destroy()` or `connected = false` crashed qs. Later
# is fine: `destroy(100)`, `Qt.callLater(() => connected = false)`.
SOCKET_OPEN = re.compile(r"\bSocket\s*\{")
SOCKET_HANDLER = re.compile(r"\bon(Error|ConnectedChanged)\s*:\s*")
SOCKET_BAD = re.compile(r"\bdestroy\(\s*\)|(?<![\w.])connected\s*=\s*false\b")


def balanced(text, start, open_="{", close="}"):
    """The index just past the bracket that closes the one at `start`."""
    depth = 0
    for i in range(start, len(text)):
        if text[i] == open_:
            depth += 1
        elif text[i] == close:
            depth -= 1
            if depth == 0:
                return i + 1
    return len(text)


def without_call_later(body):
    """`body` with every `Qt.callLater(…)` blanked out (what it runs comes later)."""
    out = body
    for m in reversed(list(re.finditer(r"Qt\.callLater\s*\(", body))):
        end = balanced(body, m.end() - 1, "(", ")")
        out = out[:m.start()] + " " * (end - m.start()) + out[end:]
    return out


def socket_handler_problems(text):
    """[(line, handler, what)] for each `destroy()` / `connected = false` run straight inside a
    Socket's onError or onConnectedChanged."""
    bad = []
    for s in SOCKET_OPEN.finditer(text):
        end = balanced(text, s.end() - 1)
        for h in SOCKET_HANDLER.finditer(text, s.end(), end):
            start = h.end()
            if text.startswith("{", start):
                stop = balanced(text, start)
            else:
                nl = text.find("\n", start)
                stop = end if nl < 0 else min(nl, end)
            body = without_call_later(text[start:stop])
            for m in SOCKET_BAD.finditer(body):
                bad.append((text.count("\n", 0, start + m.start()) + 1, "on" + h.group(1), m.group(0)))
    return bad


def lint_socket_handlers():
    bad = []
    for root in (KIT, PARTS, SURFACES):
        for f in repo_files(root):
            if f.suffix == ".qml" and not f.is_symlink():
                for line, handler, what in socket_handler_problems(read_text(f)):
                    bad.append(f"{rel(f)}:{line}: `{what}` inside a Socket's {handler}")
    if bad:
        report("FAIL", "a Socket closed or destroyed inside its own signal (crashes qs; use destroy(100) or Qt.callLater): " + ", ".join(bad[:8]))
    else:
        report("ok", "no Socket is closed or destroyed inside its own onError or onConnectedChanged")


# One time format: a time of day is written by kit/bar/clock.js, in the format picked on Region &
# Location. A Qt time format of its own elsewhere shows 24 h whatever the user picked. Tests and docs may
# name one; the setting's default and its migration name the stored value.
TIME_FORMAT = re.compile(r'"[^"\n]*[Hh]{2}:mm')
TIME_FORMAT_ALLOWED = {"kit/bar/clock.js", "parts/region/defaults.js", "parts/region/part.json"}
# The same for a day and month: kit/bar/dates.js names the styles, in the language of dates.
DATE_FORMAT = re.compile(r'"d+,? d\.? MMM')


# Every problem doctor names carries its fix: `fix=` (drift doctor --fix, Settings' Fix
# button) or a `# no-fix: <why>` comment on the line before the call.
FIX_FILES = ("bin/drift_lib/doctor.py", "bin/drift_lib/tools.py")


def fixless_problems(text):
    """[line] of report("WARN"|"FAIL", …) calls with neither a fix nor a no-fix comment."""
    import ast
    lines = text.splitlines()
    out = []
    for n in ast.walk(ast.parse(text)):
        if isinstance(n, ast.Call) and getattr(n.func, "id", "") == "report" and n.args \
                and isinstance(n.args[0], ast.Constant) and n.args[0].value in ("WARN", "FAIL"):
            if any(k.arg == "fix" for k in n.keywords):
                continue
            if n.lineno >= 2 and "# no-fix:" in lines[n.lineno - 2]:
                continue
            out.append(n.lineno)
    return out


def lint_fixes():
    fixed = reasons = 0
    bad = []
    for name in FIX_FILES:
        text = read_text(REPO / name)
        fixed += text.count("fix=repair(")
        reasons += text.count("# no-fix:")
        bad += [f"{name}:{i}" for i in fixless_problems(text)]
    if bad:
        report("FAIL", "a doctor problem without a fix: give it `fix=repair(…)` or a `# no-fix: <why>` line before it: " + ", ".join(bad[:8]))
    else:
        report("ok", f"doctor's problems: {fixed} carry a fix, {reasons} say why they have none")


def lint_time_formats():
    bad, dates = [], []
    for f in repo_files():
        name = rel(f)
        if f.is_symlink() or f.suffix not in (".qml", ".js", ".json", ".py") or name.startswith("tests/") or name in TIME_FORMAT_ALLOWED:
            continue
        for i, line in enumerate(read_text(f).splitlines()):
            if TIME_FORMAT.search(line) and f != Path(__file__):
                bad.append(f"{name}:{i + 1}")
            if DATE_FORMAT.search(line) and f != Path(__file__) and name != "kit/bar/dates.js":
                dates.append(f"{name}:{i + 1}")
    if bad:
        report("FAIL", "writes a time with a format of its own; use Clock.time / Clock.range (kit/bar/clock.js): " + ", ".join(bad[:8]))
    else:
        report("ok", "times of day: written by kit/bar/clock.js only")
    if dates:
        report("FAIL", "writes a date with a pattern of its own; use Dates.text(date, style, look) (kit/bar/dates.js): " + ", ".join(dates[:8]))
    else:
        report("ok", "dates: written by kit/bar/dates.js only")


# Old names: the part is Quick Settings, the pages are Appearance, Screen & Sleep, Windows and
# Updates. Nothing outside the migrations says the old ones; STANDARDS and the rule's
# test name the words it bans.
OLD_WORDS = re.compile(r"control[ -]cent(re|er)|drift · (Style|Idle)\b|Settings → (Hyprland|Drift|Style)\b|DriftSettings\.plugins?\b", re.I)
# Quick Settings' old files and keys (ControlCentre.qml, Cc*.qml, the cc* keys): a migration
# step in a part.json ("from": …) still names them.
OLD_NAMES = re.compile(r"\bControlCentre\b|\bCc[A-Z]\w*|\bshowCc[A-Z]\w*|\bcc(TileOrder|Order|Disks)\b")
# What the renames left: Quick Settings' popout kept the id `cc`, and comments named
# DankMaterialShell as their reference ("as DMS's …"). A file modelled on it says so once in its
# header, in full ("Modelled on DankMaterialShell (MIT)").
OLD_ID = re.compile(r"^\s*id:\s*cc\s*$")
DMS_COMMENT = re.compile(r"(//|#|--).*\bDMS\b")
OLD_WORDS_ALLOWED = {"docs/STANDARDS.md", "tests/unit/test_lint_words.py", "tests/unit/test_migrate_quick_settings.py"}


# The size steps' old names: settings pages' Ui.spacing*/fontSize*/iconSize*/cornerRadius*
# and bar widgets' look.gap*/…TextSize/…IconSize/cornerRadius. `look` keeps them as aliases for
# drop-ins (kit/qs/look.js `oldNames`); inside the repo every file uses the Sizes names.
OLD_SIZE_NAMES = re.compile(r"\bUi\.(spacing(XXS|XS|SM|S|M|L|XL)|fontSize\w+|iconSize(Small|Medium|Large)?|cornerRadius\w*)\b"
                            r"|\blook\??\.(gap(XXS|XS|SM|S|M|L|XL)|(xs|small|medium|large)TextSize|(small|medium|large)IconSize|cornerRadius)\b")


def lint_old_size_names():
    bad = []
    for f in repo_files():
        name = rel(f)
        if f.suffix not in (".qml", ".js", ".mjs") or f.is_symlink() or not f.is_file():
            continue
        for i, line in enumerate(read_text(f, errors="ignore").splitlines()):
            if OLD_SIZE_NAMES.search(line):
                bad.append(f"{name}:{i + 1}")
    if bad:
        report("FAIL", "a size step by its old name (Ui.spacingS, Ui.fontSizeSmall, look.gapS, look.smallTextSize, "
               "look.cornerRadius …); take the Sizes name (spaceS, textS, radiusS …): " + ", ".join(bad[:12]))
    else:
        report("ok", "size names: Ui and look read the steps by the Sizes names")


def lint_old_words():
    bad = []
    for f in repo_files():
        name = rel(f)
        if f.is_symlink() or not f.is_file() or name in OLD_WORDS_ALLOWED or f == Path(__file__):
            continue
        try:
            text = read_text(f)
        except (OSError, UnicodeDecodeError):
            continue
        # Asked of the whole file first: line by line only where one of them is.
        hit = OLD_WORDS.search(text) or OLD_NAMES.search(text) or DMS_COMMENT.search(text) or "cc" in text
        lines = text.splitlines() if hit else []
        qml, md = f.suffix == ".qml", f.suffix == ".md"
        if OLD_NAMES.match(f.name) or f.name.lower() == "cc.qml":
            bad.append(name)
        bad += [f"{name}:{i + 1}" for i, line in enumerate(lines)
                if OLD_WORDS.search(line) or (OLD_NAMES.search(line) and '"from":' not in line)
                or (qml and OLD_ID.match(line))
                or (not md and DMS_COMMENT.search(line))]
    if bad:
        report("FAIL", "an old name (control centre, ControlCentre, Cc*, cc* keys, `id: cc`, DMS in a comment, drift · Style, drift · Idle, Settings → Hyprland/Drift/Style; "
                       "STANDARDS → Words; DriftSettings.plugin is store): " + ", ".join(bad[:8]) + (f" and {len(bad) - 8} more" if len(bad) > 8 else ""))
    else:
        report("ok", "words: no old page or part names")


# Parts are self-contained: no file outside parts/ and tests/ names a widget, so removing a
# widget's folder removes it completely and adding one needs no edit anywhere else; what several parts
# share is in the core (kit/, surfaces/, bin/). A widget id counts as named in quotes (`"<id>"`) or in
# a path (`parts/<id>`). Docs (*.md) may name widgets. What a file may name anyway, and why; an entry
# that excuses nothing any more fails, so the list stays true. `*`: every widget id.
WIDGET_IDS_ALLOWED = {
    ("surfaces/bar/notifications/NotifLink.qml", "time"): "a notification's `time` field, not the widget",
    ("bin/drift_lib/doctor.py", "time"): "doctor.json's `time` field, not the widget",
    ("bin/drift_lib/testing.py", "time"): "the `time` field of test data (a notification, doctor.json), not the widget",
    ("bin/drift-wallpaper", "time"): "rotateMode's value \"time\" (once a day), not the widget",
}
OWN_FOLDERS = ("parts/", "tests/")


def widget_id_names(text, ids):
    """[(line, id)]: where `text` names one of the widget `ids` in quotes or in a parts/ path."""
    alt = "|".join(sorted(map(re.escape, ids), key=len, reverse=True))
    pattern = re.compile(rf"""(["'])({alt})\1|\bparts/({alt})(?![\w-])""")
    return [(text.count("\n", 0, m.start()) + 1, m.group(2) or m.group(3)) for m in pattern.finditer(text)]


def lint_widget_ids(reg):
    ids = [p["id"] for p in reg["parts"] if p["kind"] == "widget"]
    code, out = run(["git", "-C", str(REPO), "ls-files"])
    if code != 0 or not ids:
        return
    before, used, n = common.fails, set(), 0
    for name in out.splitlines():
        f = REPO / name
        if name.startswith(OWN_FOLDERS + (".github/",)) or name.endswith(".md") or not f.is_file() or f.is_symlink():
            continue
        try:
            text = read_text(f)
        except (OSError, UnicodeDecodeError):
            continue
        if f.resolve() == Path(__file__).resolve():
            # The lists of exceptions name what they allow; the rest of this file is held to the rule.
            for head in ("WIDGET_IDS_ALLOWED = {",):
                start = text.index(head)
                end = text.index("\n}", start)
                text = text[:start] + "\n" * text.count("\n", start, end) + text[end:]
        n += 1
        for line, wid in widget_id_names(text, ids):
            key = next((k for k in ((name, wid), (name, "*")) if k in WIDGET_IDS_ALLOWED), None)
            if key:
                used.add(key)
            else:
                report("FAIL", f"{name}:{line}: names the widget {wid!r}; a widget lives in parts/{wid}/ alone "
                               "(declare it in its part.json or Widget.qml, docs/WIDGETS.md → Self-contained), "
                               "or what several parts share goes into the kit")
    for (name, wid), why in WIDGET_IDS_ALLOWED.items():
        if (name, wid) not in used:
            report("FAIL", f"bin/drift_lib/lint.py: WIDGET_IDS_ALLOWED[{name}, {wid}] excuses nothing any more; remove it")
    if common.fails == before:
        report("ok", f"self-contained parts: {n} files outside parts/ and tests/ name no widget ({len(WIDGET_IDS_ALLOWED)} allowed, each with its reason)")


# One copy of each singleton per process. Quickshell serves a surface's own files as
# qs:@/qs/ URLs; a QML file loaded from a "file://" + path URL resolves its imports there instead, so
# every singleton it reaches (kit/services, kit/qs, a part's own) is built a second time: two Network
# services, two `nmcli monitor`s in the bar. Load a part's file by kit/qs/Parts' widgetUrl / pageUrl
# (Qt.resolvedUrl keeps the scheme); those work because every part folder has its qmldir (the
# qs: scheme can't list a folder, so its types are only found through one).
QML_FILE_URL = re.compile(r'"file://"\s*\+[^;]*(\.qml\b|shellDir|\.(widget|page|file)\b)')


def lint_one_instance(reg):
    before = common.fails
    folders = qml_folders()
    for folder in folders:
        want = folder_qmldir(folder)
        have = read_text((folder / "qmldir")) if (folder / "qmldir").is_file() else None
        if have != want:
            report("FAIL", f"{rel(folder)}/qmldir {'is missing' if have is None else 'does not list its QML types as they are'}; "
                           f"it must read (`singleton` for a pragma Singleton):\n" + want.rstrip())
    for q in [f for f in repo_files() if f.name == "qmldir" and (KIT in f.parents or PARTS in f.parents)]:
        if q.parent not in folders and not any(x.is_symlink() for x in q.relative_to(REPO).parents if x != Path(".")):
            report("FAIL", f"{rel(q)}: the folder has no QML types; remove it")
    files = 0
    for d in (KIT, PARTS, SURFACES):
        for f in repo_files(d):
            if f.suffix not in (".qml", ".js") or not f.is_file() or any(x.is_symlink() for x in [f, *f.parents] if x != d and x.is_relative_to(d)):
                continue
            files += 1
            for i, l in enumerate(read_text(f, errors="ignore").splitlines()):
                if QML_FILE_URL.search(l) and not l.lstrip().startswith("//"):
                    report("FAIL", f"{rel(f)}:{i + 1}: a QML file loaded from a \"file://\" + path URL gets a second copy of every "
                                   "singleton; use Parts' widgetUrl / pageUrl or Qt.resolvedUrl")
    if common.fails == before:
        report("ok", f"one instance per singleton: {len(folders)} QML folders in kit/ and parts/ have their qmldir, {files} files load no QML by a file:// path")


# The line in a shader that says how its .qsb is built.
QSB_LINE = re.compile(r"After a change:\s*(\S*qsb\b.*)$", re.M)


def qsb_program():
    return next((p for p in ("/usr/lib/qt6/bin/qsb", shutil.which("qsb6"), shutil.which("qsb")) if p and os.path.exists(p)), None)


def lint_shaders():
    """Every shader's compiled .qsb is built from its source as it is now: each .frag/.vert
    is built again with the command its "After a change:" line gives, into a temp folder, and
    compared with the tracked .qsb by `qsb -d` (the bytes differ from build to build, the shaders
    in them do not)."""
    sources = sorted(f for d in (PARTS, SURFACES, KIT) for f in d.rglob("*") if f.suffix in (".frag", ".vert"))
    if not sources:
        return
    qsb = qsb_program()
    if not qsb:
        report("WARN", f"shaders: qsb is not installed (qt6-shader-baker / qt6-shadertools), {len(sources)} not compared with their .qsb")
        return
    before = common.fails
    with tempfile.TemporaryDirectory(prefix="drift-qsb-") as tmp:
        for src in sources:
            built, kept = Path(tmp) / f"{src.name}.qsb", src.with_name(src.name + ".qsb")
            line = QSB_LINE.search(read_text(src))
            if not line:
                report("FAIL", f"{rel(src)}: no \"After a change: …qsb …\" line saying how its .qsb is built")
                continue
            if not kept.is_file():
                report("FAIL", f"{rel(src)}: no {kept.name} beside it (built with: {line.group(1)})")
                continue
            args = shlex.split(line.group(1))[1:]
            if "-o" in args:
                args[args.index("-o") + 1] = str(built)
            r = subprocess.run([qsb, *args], cwd=src.parent, capture_output=True, text=True)
            dumps = [subprocess.run([qsb, "-d", str(f)], capture_output=True, text=True).stdout for f in (built, kept)]
            if r.returncode != 0 or not built.is_file():
                report("FAIL", f"{rel(src)}: does not build: {(r.stderr or r.stdout).strip()[:300]}")
            elif dumps[0] != dumps[1]:
                report("FAIL", f"{rel(kept)} is not built from {src.name} as it is now: run, in {rel(src.parent)}: {line.group(1)}")
    if common.fails == before:
        report("ok", f"shaders: {len(sources)} .qsb files built from their source as it is now")


def lint_drop_in_template():
    """templates/drop-in and examples/widgets (what `drift new drop-in` copies): each widget.json has
    the shape schemas/widget.schema.json gives a drop-in's manifest (doctor holds the machine's drop-ins
    to it), and no example has the name of a part, which the bar would draw instead."""
    before = common.fails
    folders = pill_templates()[1:]
    for d in folders:
        f = d / "widget.json"
        data, err = load_json(f)
        shape = [err] if data is None else schema.problems(data, schema.load("widget"))
        if shape:
            report("FAIL", f"{rel(f)} (schemas/widget.schema.json): " + "; ".join(shape))
        if (PARTS / d.name).exists():
            report("FAIL", f"{rel(d)}: named like the part {d.name}: the bar would draw that one; give the example another name")
    if common.fails == before:
        report("ok", f"drop-in template and {len(folders) - 1} examples: widget.json has its shape, no name a part has")


def lint():
    reg = registry()
    lint_registry(reg)
    lint_settings(reg)
    lint_migrations(reg)
    lint_declared(reg)
    lint_widgets(reg)
    lint_pill_text(reg)
    lint_popout_text(reg)
    lint_popout_layout(reg)
    lint_motion(reg)
    lint_colours()
    lint_durations()
    lint_notify()
    lint_kit_members()
    lint_surface_names()
    lint_config_aliases()
    lint_sizes(reg)
    lint_pill_sizes()
    lint_font_defaults()
    lint_controls()
    lint_paths()
    lint_runtime_paths()
    lint_env_reads()
    lint_helpers(repo_files(), read_text)
    lint_test_waits()
    lint_step_waits()
    lint_time_sliders()
    lint_shadow_values()
    lint_default_again()
    lint_default_coalesce()
    lint_live_files()
    lint_models()
    lint_windows()
    lint_monitors()
    lint_ipc()
    lint_states()
    lint_text_format()
    lint_exemptions(reg)
    lint_part_uses(reg)
    lint_time_keys()
    lint_duplicates(reg)
    lint_links(reg)
    lint_json(reg)
    lint_deps(reg)
    lint_drop_in_template()
    lint_shaders()
    lint_network(REPO, repo_files(), read_text, code_only)
    lint_programs(reg)
    lint_surfaces(reg)
    lint_syntax(reg)
    lint_docs(reg)
    lint_doc_pages(reg)
    lint_host_free()
    lint_machine_paths()
    lint_deny_words(repo_files())
    lint_notice()
    lint_appear_progress()
    lint_socket_handlers()
    lint_time_formats()
    lint_fixes()
    lint_old_words()
    lint_old_size_names()
    lint_widget_ids(reg)
    lint_one_instance(reg)
    return reg
