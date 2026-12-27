"""What `drift` and the bin/drift-* helpers share: the one atomic write, the usage answer of a
helper's command line, whether the Hyprland config loads Drift's module, the processes of this
user, Hyprland's socket paths and Drift's own notification (notify_args). Standard library only: every helper imports it, the services too."""
import json
import os
import re
import sys
import tempfile
from pathlib import Path

# Drift's address and the name it gives in every request it makes (docs/NETWORK.md). No version and
# nothing about the machine. The QML side has the same two in kit/qs/agent.js.
PROJECT_URL = "https://github.com/wrecks-code/drift"
USER_AGENT = f"Drift (+{PROJECT_URL})"


def log(name, *parts):
    """A helper's log line, the one form for every Drift program: `<name>: <text>` on
    stderr, which a unit's journal keeps (`journalctl --user -u drift-*`). Shell helpers:
    `drift_log` in bin/drift_lib/log.sh."""
    print(f"{name}:", *parts, file=sys.stderr, flush=True)


def write_atomic(path, text):
    """Replace `path` with `text` in one step: a temp file of its own name in the same folder, flushed
    to disk, renamed over it (a reader sees the old file or the new one, never a mix; two writers at
    once each rename a whole file). Keeps the mode. A link is replaced, not written through: pass
    path.resolve() to write the file it points to."""
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    try:
        mode = path.stat().st_mode & 0o7777
    except FileNotFoundError:
        mask = os.umask(0)
        os.umask(mask)
        mode = 0o666 & ~mask
    fd, tmp = tempfile.mkstemp(dir=path.parent, prefix=f".{path.name}.", suffix=".tmp")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            fh.write(text)
            fh.flush()
            os.fsync(fh.fileno())
        os.chmod(tmp, mode)
        os.replace(tmp, path)
    except BaseException:
        Path(tmp).unlink(missing_ok=True)
        raise


def usage(doc, argv):
    """The exit code for a command line a helper does not run: `-h`/`--help` prints `doc` and is 0;
    anything else prints what was wrong and `doc` to stderr and is 2, a usage error as for `drift`.
    Nothing runs either way."""
    if argv in (["-h"], ["--help"]):
        print(doc.strip())
        return 0
    word = next((a for a in argv if a.startswith("-")), argv[0] if argv else "")
    print(f"{Path(sys.argv[0]).name}: {'unknown word ' + repr(word) if word else 'a word is missing'}\n\n{doc.strip()}",
          file=sys.stderr)
    return 2


def check_args(argv, doc, allowed):
    """Ends the program (usage) unless argv is one of the `allowed` command lines (lists). Returns argv."""
    if argv not in [list(a) for a in allowed]:
        sys.exit(usage(doc, argv))
    return argv


# A `require "x"`, `require("x")` or `pcall(require, "x")` outside a comment; group 1 is the module.
REQUIRE = re.compile(r"""^[^-\n]*?(?:require\s*\(?\s*|pcall\s*\(\s*require\s*,\s*)["']([\w.\-]+)["']""", re.M)


def required(hypr):
    """Every module name `hypr`/hyprland.lua pulls in, directly or through the files it requires.
    Drift's own module is not followed: what it requires says nothing about the machine."""
    hypr = Path(hypr)
    names, todo = set(), ["hyprland"]
    while todo:
        name = todo.pop()
        f = hypr / (name.replace(".", "/") + ".lua")
        if name == "drift" or not f.is_file():
            continue
        try:
            found = REQUIRE.findall(f.read_text(errors="replace"))
        except OSError:
            continue
        for n in found:
            if n not in names:
                names.add(n)
                todo.append(n)
    return names


def loads_drift(hypr):
    """The Hyprland config in the folder `hypr` loads Drift's module (hypr/drift.lua)."""
    return "drift" in required(hypr)


def own_commands(proc=Path("/proc")):
    """argv of every process of this user."""
    uid = os.getuid()
    cmds = []
    proc = Path(proc)
    for d in proc.iterdir() if proc.is_dir() else ():
        try:
            if d.name.isdigit() and d.stat().st_uid == uid:
                cmds.append([a.decode(errors="replace") for a in (d / "cmdline").read_bytes().split(b"\0") if a])
        except OSError:
            continue
    return cmds


def hypr_folder(env=None):
    """The folder of the running Hyprland's sockets: $XDG_RUNTIME_DIR/hypr/$HYPRLAND_INSTANCE_SIGNATURE."""
    env = os.environ if env is None else env
    from .paths import runtime_dir
    return runtime_dir(env) / "hypr" / env.get("HYPRLAND_INSTANCE_SIGNATURE", "")


def hypr_sockets(env=None):
    """(request socket, event socket) of the running Hyprland."""
    folder = hypr_folder(env)
    return folder / ".socket.sock", folder / ".socket2.sock"


def process_name(argv):
    """A process's program name; for a Python script the script's (blueman-applet is one)."""
    if not argv:
        return ""
    name = Path(argv[0]).name
    if name.startswith("python") and len(argv) > 1 and not argv[1].startswith("-"):
        return Path(argv[1]).name
    return name


def running(cmds, names):
    """Which of the program `names` run among these argvs (own_commands), sorted."""
    return sorted({process_name(c) for c in cmds} & set(names))


# Bluetooth agents that make themselves BlueZ's default: with one of them running, Drift's
# drift-bt-agent leaves pairing to it (and `drift doctor` says so).
PAIRING_AGENTS = ("blueman-applet", "bt-agent")


def as_list(x):
    """A list setting in either form: an array as is; text that is a JSON array (the drive
    picks) parsed; other text split at commas and trimmed, empty parts left out ("a, b" -> ["a",
    "b"], "," -> []); anything else []. kit/qs/settings.js `list` is the same for QML."""
    if isinstance(x, list):
        return x
    if not isinstance(x, str):
        return []
    if x.lstrip().startswith("["):
        try:
            v = json.loads(x)
        except ValueError:
            v = None
        if isinstance(v, list):
            return v
    return [t.strip() for t in x.split(",") if t.strip()]


# Drift's own notifications: one app name, as kit/qs/notify.js.
NOTIFY_APP = "Drift"


def notify_args(summary, body="", icon=None, urgency=None, actions=None, extra=()):
    """notify-send's command line for one of Drift's notifications. `actions` {id: label};
    `extra` more of notify-send's options (--wait, -t ms)."""
    a = ["notify-send", "-a", NOTIFY_APP]
    if urgency:
        a += ["-u", urgency]
    if icon:
        a += ["-i", icon]
    for k, label in (actions or {}).items():
        a += ["-A", f"{k}={label}"]
    return a + list(extra) + [summary, body]
