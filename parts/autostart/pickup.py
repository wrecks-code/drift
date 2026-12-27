"""Bring back open apps (drift-autostart record, pick-up): the snapshot of the open windows and what
a login starts from it. hypr/drift/pickup.lua says which windows there are and puts the new ones in
their place; which app a window is, what is worth starting again and in what order is decided here.

The snapshot is ~/.local/state/drift/autostart/open-apps.json (mode 600): for every window its desktop
entry's id, its class, its monitor and workspace. No title, no document, no command line."""
import json
import os
import re
import shlex
import subprocess
import time
from pathlib import Path

from drift_lib.helpers import hypr_folder, notify_args, write_atomic
from drift_lib.luastring import quote
from drift_lib.paths import CONFIG_HOME, DATA_HOME, DRIFT_STATE

SNAPSHOT = DRIFT_STATE / "autostart/open-apps.json"
# Apps that are there for one task or one file and come up empty: not worth starting again. Games and
# launchers have the category Game; pickup.lua leaves out what runs as one.
ONE_OFF = {"Game", "Settings", "DesktopSettings", "HardwareSettings", "PackageManager", "Viewer", "Calculator"}
NETWORK = {"Network", "WebBrowser", "Email", "InstantMessaging", "Chat"}
SHELLS = {"sh", "bash", "zsh", "fish", "dash", "ksh", "tcsh", "nu", "elvish", "xonsh", "login", "gitstatusd"}
OPTION = re.compile(r"^--[\w-]+=.")
WINDOW_WAIT = 12  # seconds the next app waits for this one's window
SETTLE = 1.5  # seconds an app has to open the rest of its windows itself (a browser's last session)
MONITOR_WAIT = 20  # seconds a monitor of before has to appear
PAUSE = 0.7  # seconds between two apps
ALL = 150  # seconds after which nothing more is started
ANSWER = 3600  # seconds the notification's button works
SHOWN = 60  # seconds the notification stays in sight before it is only in the list


# ---- which app a window is (kit/qs/AppLookup.qml has the same rules for the dock) ----

def data_dirs():
    system = os.environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share"
    return [Path(d) / "applications" for d in [DATA_HOME, *system.split(":")] if d]


def apps(read_entry, command_of):
    """Every installed app by desktop id, the first folder's file of an id winning."""
    out, seen = {}, set()
    for folder in data_dirs():
        for path in sorted(folder.rglob("*.desktop")) if folder.is_dir() else ():
            i = str(path.relative_to(folder)).replace("/", "-").removesuffix(".desktop")
            if i in seen:
                continue
            seen.add(i)
            keys = read_entry(path)
            if not keys or keys.get("Type", "Application") != "Application" or keys.get("Hidden", "").lower() == "true":
                continue
            argv = command_of(keys, path)
            out[i] = {"id": i, "name": keys.get("Name") or i, "class": keys.get("StartupWMClass", ""), "argv": argv,
                      "program": os.path.basename(program(argv)), "options": [a for a in argv if OPTION.match(a)],
                      "categories": set(keys.get("Categories", "").split(";")) - {""},
                      "hidden": keys.get("NoDisplay", "").lower() == "true"}
    return out


def program(argv):
    """The first word past `env` and its assignments."""
    rest = list(argv)
    if rest and os.path.basename(rest[0]) == "env":
        rest = rest[1:]
        while rest and (rest[0].startswith("-") or "=" in rest[0]):
            rest = rest[1:]
    return rest[0] if rest else ""


def siblings(app, known):
    """Other entries of the same program with options of their own: its other profiles."""
    return [a for a in known.values() if a["id"] != app["id"] and not a["hidden"] and app["program"]
            and a["program"] == app["program"] and set(a["options"]) - set(app["options"])]


def profile(app, known, line):
    """Of `app` and its other profiles the one the command line `line` was started as."""
    said = f" {line} "
    own = [(len(set(a["options"]) - set(app["options"])), a) for a in siblings(app, known)
           if all(f" {o} " in said for o in set(a["options"]) - set(app["options"]))]
    return max(own, key=lambda x: x[0])[1] if own else app


def app_of(cls, line, known):
    """The entry of a window: by its class (the id or StartupWMClass), else the single one whose
    program's whole path is in the command line; None when there is none."""
    low = cls.lower()
    # Two profiles can name one class: the plain one stands for it, profile() tells them apart.
    found = known.get(cls) or next((a for a in known.values() if a["id"].lower() == low), None) \
        or min((a for a in known.values() if a["class"].lower() == low), key=lambda a: (a["hidden"], len(a["options"])), default=None)
    if not found:
        words = line.split(" ")
        hits = [a for a in known.values() if program(a["argv"]).startswith("/") and program(a["argv"]) in words]
        found = hits[0] if len(hits) == 1 else None
    return found and profile(found, known, line)


def command_line(pid):
    try:
        return (Path("/proc") / str(pid) / "cmdline").read_bytes().replace(b"\0", b" ").decode(errors="replace").strip()
    except OSError:
        return ""


# ---- recording ----

def processes():
    """(pid, parent, terminal, name) of every process."""
    out = []
    for stat in Path("/proc").glob("[0-9]*/stat"):
        try:
            text = stat.read_text(errors="replace")
        except OSError:
            continue
        name, rest = text[text.index("(") + 1:text.rindex(")")], text[text.rindex(")") + 2:].split()
        out.append((int(stat.parent.name), int(rest[1]), int(rest[4]), name))
    return out


def busy_terminals(pid, table):
    """How many of the terminals `pid` opened run something other than a shell."""
    below, todo = set(), {pid}
    while todo:
        todo = {p for p, parent, _, _ in table if parent in todo} - below
        below |= todo
    own = next((tty for p, _, tty, _ in table if p == pid), 0)
    return len({tty for p, _, tty, name in table if p in below and tty not in (0, own) and name not in SHELLS})


def parse(text):
    """pickup.lua's listing: (windows, what each monitor shows)."""
    windows, shown = [], []
    for line in text.splitlines():
        f = line.split("\t")
        if f[0] == "window" and len(f) == 7:
            windows.append({"class": f[1], "pid": int(f[2]), "floating": f[3] == "1", "workspace": int(f[4]), "monitor": f[5], "name": f[6]})
        elif f[0] == "shown" and len(f) == 4:
            shown.append({"workspace": int(f[1]), "monitor": f[2], "name": f[3]})
    return windows, shown


def snapshot(text, known, line_of=command_line, table=processes):
    windows, shown = parse(text)
    kept, busy, procs = [], {}, None
    for w in windows:
        app = app_of(w["class"], line_of(w["pid"]), known)
        if not app or app["hidden"] or app["id"].startswith("drift-") or app["categories"] & ONE_OFF:
            continue
        if "TerminalEmulator" in app["categories"]:
            procs = procs if procs is not None else table()
            left = busy.setdefault(w["pid"], busy_terminals(w["pid"], procs))
            if left:
                busy[w["pid"]] -= 1
                continue
        kept.append((app["id"], w))
    # A dialog or a palette beside an app's windows comes with the app.
    plain = {i for i, w in kept if not w["floating"]}
    out, floats = [], set()
    for i, w in kept:
        if w["floating"] and (i in plain or i in floats):
            continue
        if w["floating"]:
            floats.add(i)
        out.append({"app": i, **{k: w[k] for k in ("class", "monitor", "name", "workspace", "floating")}})
    return {"version": 1, "windows": out, "shown": shown}


def load(path=None):
    try:
        data = json.loads((path or SNAPSHOT).read_text())
        assert data["version"] == 1
        for w in data["windows"]:
            assert all(isinstance(w[k], str) for k in ("app", "class", "monitor", "name")) and isinstance(w["workspace"], int)
        for s in data["shown"]:
            assert isinstance(s["workspace"], int) and isinstance(s["monitor"], str) and isinstance(s["name"], str)
        return data
    except (OSError, ValueError, KeyError, TypeError, AssertionError):
        return {"version": 1, "windows": [], "shown": []}


def ending():
    """The session or the machine is on its way down: its windows close because of that."""
    def says(*cmd):
        try:
            return subprocess.run(cmd, capture_output=True, text=True, timeout=5).stdout.strip()
        except (OSError, subprocess.SubprocessError):
            return ""
    return says("busctl", "--system", "get-property", "org.freedesktop.login1", "/org/freedesktop/login1",
                "org.freedesktop.login1.Manager", "PreparingForShutdown") == "b true" \
        or says("systemctl", "--user", "is-active", "graphical-session.target") in ("inactive", "deactivating")


def save(new, going_down=ending):
    old = load()
    if new == old:
        return False
    if len(new["windows"]) < len(old["windows"]) and going_down():
        return False
    SNAPSHOT.parent.mkdir(parents=True, exist_ok=True)
    SNAPSHOT.touch(mode=0o600)
    SNAPSHOT.chmod(0o600)
    write_atomic(SNAPSHOT, json.dumps(new, indent=1, ensure_ascii=False) + "\n")
    return True


# ---- bringing back ----

def by_command(command, name, known):
    """The app a line of the autostart list starts, or None."""
    try:
        words = shlex.split(command)
    except ValueError:
        words = command.split()
    while words and (words[0] in ("env", "exec") or re.match(r"^\w+=", words[0])):
        words = words[1:]
    if not words:
        return None
    if words[0] == "gtk-launch" and len(words) > 1:
        return known.get(words[1].removesuffix(".desktop"))
    if words[:2] == ["flatpak", "run"]:
        return next((known[w] for w in words[2:] if w in known), None)
    first = os.path.basename(words[0])
    same = [a for a in known.values() if first and a["program"] == first and not a["hidden"]]
    same.sort(key=lambda a: (a["id"] != first, len(a["options"]), len(a["argv"])))
    if same:
        return profile(same[0], known, " ".join(words))
    return next((a for a in known.values() if a["name"].lower() == name.lower()), None)


def started_elsewhere(known, entries, installed, units, lua):
    """{app id: whether its line says where its window goes} of what a login starts already: the
    list's lines that are on, installed apps' own entries, the user's services, custom.lua."""
    out = {}
    for e in entries:
        app = e["on"] and by_command(e["command"], e["name"], known)
        if app:
            out[app["id"]] = out.get(app["id"], False) or bool(e["place"])
    for e in installed:
        app = e["on"] and (known.get(e["id"].removesuffix(".desktop")) or by_command(shlex.join(e["command"]), e["name"], known))
        if app:
            out.setdefault(app["id"], False)
    for line in [l for l in lua.splitlines() if "exec_cmd" in l and not l.lstrip().startswith("--")]:
        for m in re.finditer(r'"([^"]*)"|\'([^\']*)\'|\[\[(.*?)\]\]', line):
            app = by_command(m[1] or m[2] or m[3] or "", "", known)
            if app:
                out[app["id"]] = True
    for a in known.values():
        if a["program"] in units:
            out[a["id"]] = True
    return out


def groups(saved, known, elsewhere):
    """What to start, one entry an app: {app, windows, start}. An app the login starts already is only
    put in its place, and not even that when its own line does. Apps that were in sight come first."""
    seen = {(s["monitor"], s["name"], s["workspace"]) for s in saved["shown"]}
    out = {}
    for w in saved["windows"]:
        app = known.get(w["app"])
        if app and not elsewhere.get(w["app"], False):
            out.setdefault(w["app"], {"app": app, "windows": [], "start": w["app"] not in elsewhere})["windows"].append(w)
    return sorted(out.values(), key=lambda g: not any((w["monitor"], w["name"], w["workspace"]) in seen for w in g["windows"]))


def lua(value):
    if isinstance(value, bool):
        return "true" if value else "false"
    if isinstance(value, int):
        return str(value)
    if isinstance(value, str):
        return quote(value)
    if isinstance(value, dict):
        return "{ " + ", ".join(f"[{quote(k)}] = {lua(v)}" for k, v in value.items()) + " }"
    return "{ " + ", ".join(lua(v) for v in value) + " }"


def expectations(group, known):
    """What pickup.lua knows the app's windows by: the class, and between profiles the options."""
    app = group["app"]
    same = [set(a["options"]) for a in known.values() if a["id"] != app["id"] and not a["hidden"] and a["program"] == app["program"]]
    others = [sorted(set(a["options"]) - set(app["options"])) for a in siblings(app, known)]
    own = sorted(set(app["options"]) - set.intersection(*same)) if same else []
    return [{**{k: w[k] for k in ("class", "monitor", "name", "workspace")}, "floating": w.get("floating") is True,
             "with": own, "without": others} for w in group["windows"]]


def hyprctl(*args):
    try:
        return subprocess.run(["hyprctl", *args], capture_output=True, text=True, timeout=10).stdout
    except (OSError, subprocess.SubprocessError):
        return ""


def tell(function, value):
    hyprctl("eval", f"if drift and drift.{function} then drift.{function}({lua(value)}) end")


def session_there():
    """This login's Hyprland still answers. After a crash the next one brings the apps back itself, and
    an app started from here would open there a second time."""
    try:
        return isinstance(json.loads(hyprctl("monitors", "-j")), list)
    except ValueError:
        return False


def open_now(app, known):
    """How many windows of this app are open."""
    try:
        windows = json.loads(hyprctl("clients", "-j"))
    except ValueError:
        return 0
    return sum(1 for w in windows if w.get("class") and (app_of(w["class"], command_line(w["pid"]), known) or {}).get("id") == app["id"])


def start(app):
    subprocess.Popen(["gtk-launch", app["id"]], start_new_session=True, stdin=subprocess.DEVNULL,
                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def wait_for(count, app, known, end):
    while time.monotonic() < end and open_now(app, known) < count:
        time.sleep(0.3)


def wait_for_monitors(saved):
    """A monitor that wakes slowly is not there right after the login."""
    end = time.monotonic() + MONITOR_WAIT
    while time.monotonic() < end:
        try:
            there = json.loads(hyprctl("monitors", "-j"))
        except ValueError:
            there = []
        if all(any(m.get("description") == w["monitor"] and (w["monitor"] or m.get("name") == w["name"]) for m in there) for w in saved["windows"]):
            return
        time.sleep(1)


def bring_back(todo, shown, known):
    """Starts the apps one after the other, each once the one before has its window. An app gets a
    second start only when it did not open its other windows itself."""
    end = time.monotonic() + ALL
    for g in todo:
        app, wanted = g["app"], len(g["windows"])
        have = open_now(app, known)
        if have >= wanted:
            continue
        g["windows"] = g["windows"][have:]
        tell("pick_up_expect", expectations(g, known))
        while have < wanted and time.monotonic() < end:
            if not session_there():
                return
            start(app)
            wait_for(have + 1, app, known, min(end, time.monotonic() + WINDOW_WAIT))
            if wanted > have + 1:
                time.sleep(SETTLE)
            now = open_now(app, known)
            if now <= have:
                break
            have = now
        time.sleep(PAUSE)
    tell("pick_up_done", shown)


def names_line(names, most=3):
    if len(names) <= most:
        return names[0] if len(names) == 1 else ", ".join(names[:-1]) + " and " + names[-1]
    return ", ".join(names[:most]) + f" and {len(names) - most} more"


def notification(todo):
    n = len(todo)
    return notify_args("Open last time", names_line([g["app"]["name"] for g in todo]), icon="drift",
                       actions={"back": f"Bring back {n} app{'' if n == 1 else 's'}"}, extra=["--wait", "-t", str(SHOWN * 1000)])


def kept_file():
    """This login's copy of the snapshot, in RAM: the button still works once a new one is recorded."""
    return hypr_folder().parents[1] / f"drift-open-apps-{os.environ.get('HYPRLAND_INSTANCE_SIGNATURE', 'hyprland')}.json"


def custom_lua():
    try:
        return (CONFIG_HOME / "hypr/custom.lua").read_text(errors="replace")
    except OSError:
        return ""
