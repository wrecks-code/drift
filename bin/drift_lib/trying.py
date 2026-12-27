"""`drift try`: Drift in one window on the desktop that is already running, installed nowhere.

A nested Hyprland draws into that window and runs Drift's own session from this checkout. It lives in
a sandbox (bubblewrap), so what it cannot reach does not hang on Drift behaving well:

- the whole file system is there to read only; the home, /run (the systemd user session, D-Bus, the
  keyring, PipeWire, the desktop's sockets) and /tmp are empty ones in memory, gone with the window
- processes, users and devices of its own: no input device, no sound card, no I2C; only the graphics card
- the one thing handed in from the desktop is the open connection its window is drawn over
- the network is the machine's own, so that a browser in there works; with it, what the machine
  offers on localhost can be reached. Nothing of Drift asks for any of that

Everything in it hangs on the sandbox's first process, which hangs on this one: whatever way
`drift try` ends, the kernel ends the rest. session/try/ holds what runs inside.
"""
import json
import os
import pwd
import resource
import signal
import subprocess
import tempfile
import time
from pathlib import Path

from . import deps, wayland
from .common import report
from .paths import REPO

INSIDE = REPO / "session/try"
# The programs a Drift session finds: the system's, as at a login, not what this shell added.
PATH = "/usr/local/bin:/usr/bin:/bin"
# deps.json entries: without one of these nothing useful shows …
NEEDS = ("bubblewrap", "hyprland", "quickshell", "dbus-run-session", "material-symbols", "qt-quick-effects",
         "qt-quick-shapes", "qt-quick-dialogs", "qt-quick-window", "qt-labs-folderlistmodel")
# … and without one of these it shows, but not as it is meant to.
BETTER = ("awww", "manrope", "papirus-icon-theme")
# What a program needs to know of this machine; everything else of the environment stays outside.
PASSED = ("LANG", "LANGUAGE", "TZ")
# Fonts, icons and themes installed for this user only; nothing else of the home is there.
LOOKS = (".local/share/fonts", ".fonts", ".local/share/icons", ".icons", ".local/share/themes", ".themes")
# Empty in there: hardware that programs switch through /sys or list from it, what the distribution
# starts with every session (tray applets, printer and update notices), the login's picture and the journal.
EMPTY = ("/sys/class/backlight", "/sys/class/leds", "/sys/class/bluetooth", "/etc/xdg/autostart", "/var/lib/AccountsService", "/var/log/journal")
WINDOW = (1440, 900)
SMALLEST = (960, 600)
# A D-Bus of its own without a service it could start (no portal, no keyring): `drift test`'s too.
PRIVATE_BUS = """<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN"
 "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig>
  <type>session</type>
  <listen>unix:tmpdir=/tmp</listen>
  <auth>EXTERNAL</auth>
  <policy context="default">
    <allow send_destination="*" eavesdrop="true"/>
    <allow eavesdrop="true"/>
    <allow own="*"/>
  </policy>
</busconfig>
"""


def window_size(screens):
    """The window: WINDOW, or what leaves some of the desktop to see on a smaller screen."""
    if not screens:
        return WINDOW
    room = (screens[0][0] * 9 // 10, screens[0][1] * 85 // 100)
    return tuple(max(least, min(want, have)) // 2 * 2 for want, have, least in zip(WINDOW, room, SMALLEST))


def programs_missing():
    """[(what is wrong, how to put it right)] for the programs, and the ids of the BETTER ones missing."""
    before = dict(os.environ)
    cache = tempfile.TemporaryDirectory(prefix="drift-try-")
    # fc-list would leave its font cache in the home.
    os.environ.update(PATH=PATH, XDG_CACHE_HOME=cache.name)
    try:
        dist, name = deps.distro()
        gone = deps.missing(set(NEEDS))
        out = []
        if gone:
            out.append(("not installed: " + ", ".join(e["id"] for e in gone), deps.hint([e["id"] for e in gone])))
        for e, found in deps.outdated(set(NEEDS)):
            # The distribution's own package, or the recipe where that is older or missing.
            fix = deps.command([e], dist) if dist == "arch" else None
            out.append((f"{e['id']} {found} is too old, Drift needs {e['minVersion']['min']} or newer",
                        f"`{fix}`" if fix else f"`drift deps --build {e['id']}`"))
        return out, [e for e in deps.missing(set(BETTER))]
    finally:
        os.environ.clear()
        os.environ.update(before)
        cache.cleanup()


def sandbox_refused():
    """Why bubblewrap can't make a sandbox here (its own words), None when it can."""
    argv = ["bwrap", "--ro-bind", "/", "/", "--unshare-pid", "--proc", "/proc", "--dev", "/dev", "--", "true"]
    r = subprocess.run(argv, capture_output=True, text=True, env={"PATH": PATH})
    return None if r.returncode == 0 else (r.stderr.strip().splitlines() or ["no reason given"])[-1]


def environment(env, home, runtime):
    """All that is set inside: nothing of the desktop's session, its buses, sockets or keys."""
    out = {k: v for k, v in env.items() if k in PASSED or k.startswith("LC_")}
    out.setdefault("LANG", "C.UTF-8")
    # A shell from the home (nix, homebrew) is not there.
    shell = env.get("SHELL") or ""
    out["SHELL"] = shell if shell.startswith(("/bin/", "/usr/")) else "/bin/sh"
    user = env.get("USER") or "drift"
    return {**out, "PATH": PATH, "HOME": str(home), "USER": user, "LOGNAME": user,
            "XDG_RUNTIME_DIR": str(runtime), "XDG_CONFIG_HOME": f"{home}/.config", "XDG_STATE_HOME": f"{home}/.local/state",
            "XDG_CACHE_HOME": f"{home}/.cache", "XDG_DATA_HOME": f"{home}/.local/share",
            # The default, said because a desktop may have set more (Flatpak's, the home's).
            "XDG_DATA_DIRS": "/usr/local/share:/usr/share",
            "XDG_CURRENT_DESKTOP": "Hyprland", "XDG_SESSION_TYPE": "wayland",
            # GTK's settings in a file of that home: dconf would ask a service that is not there.
            "GSETTINGS_BACKEND": "keyfile",
            "HYPRLAND_NO_SD_NOTIFY": "1", "HYPRLAND_NO_SD_VARS": "1"}


def graphics():
    """The graphics card's devices: all there is of the machine's hardware."""
    return [p for p in [Path("/dev/dri")] + sorted(Path("/dev").glob("nvidia*")) if p.exists()]


def looks(home):
    """What of LOOKS is here, folder by folder: hicolor stays out, an install puts Drift's icon there."""
    return [p for d in LOOKS if (home / d).is_dir() for p in sorted((home / d).iterdir()) if p.name != "hicolor" and p.exists()]


def sandbox(command, env, home, runtime, repo=REPO, keep=None, handed=()):
    """The bwrap command line. `keep`: a folder that becomes the home instead of one in memory;
    `handed`: [(descriptor, path)] files put in from an open descriptor."""
    argv = ["bwrap", "--die-with-parent", "--new-session", "--unshare-user-try", "--unshare-pid", "--unshare-ipc", "--unshare-uts",
            "--unshare-cgroup-try", "--clearenv"]
    for k, v in env.items():
        argv += ["--setenv", k, v]
    argv += ["--ro-bind", "/", "/", "--proc", "/proc", "--dev", "/dev"]
    for d in graphics():
        argv += ["--dev-bind", str(d), str(d)]
    for d in EMPTY:
        if Path(d).is_dir():
            argv += ["--tmpfs", d]
    argv += ["--tmpfs", "/tmp", "--tmpfs", "/var/tmp", "--tmpfs", "/run", "--perms", "0700", "--dir", str(runtime)]
    # Name lookups: on most systems /etc/resolv.conf is a link into /run.
    resolv = os.path.realpath("/etc/resolv.conf")
    if resolv.startswith("/run/"):
        argv += ["--ro-bind-try", resolv, resolv]
    # The login's own home too, where $HOME says another one.
    login = pwd.getpwuid(os.getuid()).pw_dir
    if login != str(home) and Path(login).is_dir():
        argv += ["--tmpfs", login]
    argv += ["--bind", str(keep), str(home)] if keep else ["--perms", "0700", "--tmpfs", str(home)]
    for d in looks(Path(home)):
        argv += ["--ro-bind", str(d), str(d)]
    argv += ["--ro-bind", str(repo), str(repo)]
    # Not a checkout in there: no fetch, no commit, and a worktree installs like a clone.
    git = Path(repo) / ".git"
    if git.is_dir():
        argv += ["--tmpfs", str(git)]
    elif git.exists():
        argv += ["--ro-bind", "/dev/null", str(git)]
    for fd, path in handed:
        argv += ["--ro-bind-data", str(fd), str(path)]
    return argv + ["--"] + [str(c) for c in command]


def in_memory(text):
    """A descriptor to read `text` from, no file on the disk."""
    fd = os.memfd_create("drift-try", 0)
    os.write(fd, text.encode())
    os.lseek(fd, 0, os.SEEK_SET)
    return fd


def alive(pid):
    try:
        return Path(f"/proc/{pid}/stat").read_text().rsplit(")", 1)[1].split()[0] not in "ZX"
    except (OSError, IndexError):
        return False


def end(proc, first):
    """End the sandbox and wait until its first process, and with it every one in it, is gone."""
    if proc.poll() is None:
        try:
            os.killpg(proc.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
    proc.wait()
    until = time.monotonic() + 10
    while first and alive(first) and time.monotonic() < until:
        time.sleep(0.02)
    return not (first and alive(first))


def stopped(*_):
    raise KeyboardInterrupt


HINT = """Drift is in the window that just opened. Your own desktop and files stay as they are.

  Try   click the clock, tap Super for the launcher, right-click the wallpaper
  Keys  if your desktop keeps Super for itself, hold Ctrl+Alt instead (Ctrl+Alt+Space: the launcher)
  End   close the window, or press Ctrl+C here
"""


def try_cmd(keep=False, env=None):
    env = dict(os.environ if env is None else env)
    sock = wayland.socket_path(env)
    problems, less = programs_missing()
    if sock is None:
        problems.insert(0, ("no Wayland desktop is running here (WAYLAND_DISPLAY is not set): an X11 session or a text console can't show the window",
                            "log in to a Wayland session"))
    if not any("bubblewrap" in what for what, _ in problems):
        why = sandbox_refused()
        if why:
            problems.append((f"bubblewrap can't make a sandbox here: {why}", "allow unprivileged user namespaces; without the sandbox `drift try` does not run"))
    host = None
    if sock is not None:
        try:
            host = wayland.probe(sock)
            lacks = [n for n in wayland.NEEDED if n not in host.globals]
            if lacks:
                problems.append((f"your desktop does not offer {', '.join(lacks)}, which a nested Hyprland needs", "try it from another desktop"))
        except OSError as e:
            problems.append((f"your desktop does not answer on {sock}: {e}", "run it in a terminal of that desktop"))
    if problems:
        for what, fix in problems:
            report("FAIL", f"{what}; {fix}")
        print("\nNothing was started or changed.")
        return 1
    for e in less:
        report("WARN", f"without {e['id']}: {e['without'][0].lower()}{e['without'][1:]}")
    return run(sock, host, env, keep)


def run(sock, host, env, keep):
    home, runtime = Path.home(), Path(f"/run/user/{os.getuid()}")
    folder = Path(tempfile.mkdtemp(prefix="drift-try-")) if keep else None
    size = window_size(host.screens)
    inside = environment(env, home, runtime)
    inside.update(DRIFT_TRY_SIZE=f"{size[0]}x{size[1]}")
    connection = wayland.connect(sock)
    # Straight to the desktop where it offers what Hyprland asks for, else through the relay.
    if any(host.globals[n] < v for n, v in wayland.ASKED.items()):
        window = wayland.Relay(connection).start().client
    else:
        window = connection
    inside["WAYLAND_SOCKET"] = str(window.fileno())
    keymap = in_memory(host.keymap) if host.keymap else None
    told, tell = os.pipe()
    argv = sandbox([INSIDE / "start"], inside, home, runtime, keep=folder,
                   handed=[(keymap, "/run/drift-try/keymap.xkb")] if keymap is not None else [])
    argv[1:1] = ["--info-fd", str(tell)]
    print("Starting Drift in a window …", flush=True)
    ends = (signal.SIGINT, signal.SIGTERM, signal.SIGHUP)
    for s in ends:
        signal.signal(s, stopped)
    # 1 byte: the kernel then writes no core file and tells no crash reporter of this machine about
    # what ends in there.
    most = resource.getrlimit(resource.RLIMIT_CORE)[1]
    resource.setrlimit(resource.RLIMIT_CORE, (1 if most else 0, most))
    handed = [fd for fd in (window.fileno(), keymap, tell) if fd is not None]
    proc, first, ready, said = None, None, False, []
    try:
        proc = subprocess.Popen(argv, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace",
                                pass_fds=handed, start_new_session=True, env={"PATH": PATH})
        window.close()
        for fd in (keymap, tell):
            if fd is not None:
                os.close(fd)
        with os.fdopen(told) as f:
            first = json.loads(f.read() or "{}").get("child-pid")
        for line in proc.stdout:
            if line == "ready\n":
                ready = True
                print("\n" + HINT, flush=True)
            else:
                said.append(line)
        code = proc.wait()
    except KeyboardInterrupt:
        code = 0
        print()
    finally:
        # A second Ctrl+C must not stop the clean-up.
        for s in ends:
            signal.signal(s, signal.SIG_IGN)
        gone = end(proc, first) if proc else True
    if folder:
        print(f"Kept: {folder} (the home it ran with, logs in .local/state/drift/try)")
    if not gone:
        report("WARN", f"a process of the window is still there (pid {first})")
    if code or not ready and said:
        report("FAIL", "the window did not come up:" if not ready else "Drift's Hyprland ended by itself:")
        print("".join(said[-25:]), end="")
        return 1
    print("Drift is gone again; nothing was installed or changed.")
    return 0
