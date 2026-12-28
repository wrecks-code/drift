"""`drift test`: unit tests, self-test, headless Quickshell."""
import fcntl
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
import time
from concurrent.futures import ThreadPoolExecutor
from contextlib import contextmanager, nullcontext
from functools import lru_cache
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

from . import common
from .common import git_env, report
from .helpers import USER_AGENT, notify_args, write_atomic
from .hyprstub import hypr_socket
from .lint import POPOUT_BLOCK, lint
from .paths import DRIFT_STATE, EXAMPLES, KIT, PARTS, REPO, RUNTIME_ERRORS, SURFACES, SYSTEMD, TEMPLATES, TESTS, UNITS
from .registry import all_parts, defaults_of, read_defaults, registry
from .trying import PRIVATE_BUS


def run(cmd, timeout=30, env=None):
    """common.run with the time limits of a slower machine: DRIFT_TEST_SLOWER=2 doubles them all (the
    test shells read it for their own)."""
    return common.run(cmd, timeout * float(os.environ.get("DRIFT_TEST_SLOWER") or 1), env)


# Warnings that flooded the journal: a thumbnail file that does not exist, a vendored file Qt
# finds used before its declaration, a surface that scans a widget it cannot host.
JOURNAL_NOISE = r"|FileThumb\.qml.*Cannot open|qt\.qml\.usedbeforedeclared|Ignoring unresolvable import .* from .*/Widget\.qml"
# What a headless run's output must not hold: a runtime error, the journal's old noise, a type
# or module that did not load, an item left out because a required property was not set (the
# suite waited 30 s for it and then measured an empty card). Every runner reads it through
# headless_result; a few add their own.
HEADLESS_ERRORS = RUNTIME_ERRORS + JOURNAL_NOISE + r"|is not a type|unavailable|Required property \w+ was not initialized"
# The binding loops known when "Binding loop detected" joined RUNTIME_ERRORS: a ratchet.
# Each line is let through until its issue is fixed, and that fix removes it; any other binding loop
# fails the run. Never add to it: fix the loop instead. The showcase check runtime_errors reads it too.
KNOWN_LOOPS = {
    # By file and property, not line: a merge above a loop moves it (DriftRow's went from 119 to 133).
}
KNOWN_LOOP = "|".join(f"(?:{k})" for k in KNOWN_LOOPS)
# A machine without PipeWire or NetworkManager (CI's container) can't give the services those; the
# widgets cope, so that alone is no failure.
NO_DAEMON = r"Failed to (create|connect) pipewire context|Network will not work"


# A skipped unit test says which one and why: its reason names the tool missing here.
NODE_SKIP = re.compile(r"^\s*﹣ (.+?) \([\d.]+m?s\) # (.*)$")
PY_TEST = re.compile(r"^(\w+) \([\w.]+\)")
PY_SKIP = re.compile(r" \.\.\. skipped '(.*)'$")


def python_skips(out):
    """[(test, reason)] from `unittest -v`: a test with a docstring puts it on a line of its own."""
    skips, test = [], "?"
    for line in out.splitlines():
        t = PY_TEST.match(line)
        test = t.group(1) if t else test
        s = PY_SKIP.search(line)
        if s:
            skips.append((test, s.group(1)))
    return skips


def skip_warning(what, skips):
    """One WARN for a runner's skipped tests [(file or test, reason)], by reason: "5 skipped, untested
    here (no lua here: test_hypr.py ×40, test_games.py ×5)"."""
    if not skips:
        return
    by = {}
    for where, reason in skips:
        by.setdefault(reason, {}).setdefault(where, 0)
        by[reason][where] += 1
    parts = [f"{reason}: " + ", ".join(w + (f" ×{n}" if n > 1 else "") for w, n in sorted(ws.items())) for reason, ws in by.items()]
    report("WARN", f"{what}: {len(skips)} skipped, untested here ({'; '.join(parts)}); `drift deps` lists the test tools")


# The Python test files that take longest, in how many processes each runs: one file is one process
# otherwise, and test_hypr.py alone took 50 s, longer than all the others together side by side.
UNIT_PIECES = {"test_hypr.py": 8, "test_update.py": 6, "test_clip_share.py": 4, "test_screenshot.py": 3,
               "test_games.py": 3, "test_displays.py": 3, "test_doctor_store.py": 2}
# Every <n>th test of a file, from the <k>th: the pieces together are the whole file, whatever is in it.
UNIT_PIECE = """import sys, unittest
folder, name, k, n = *sys.argv[1:3], *map(int, sys.argv[3:])
def flat(s):
    for t in s:
        yield from flat(t) if isinstance(t, unittest.TestSuite) else (t,)
tests = sorted(flat(unittest.defaultTestLoader.discover(folder, name)), key=lambda t: t.id())[k::n]
r = unittest.TextTestRunner(verbosity=2).run(unittest.TestSuite(tests))
sys.exit(0 if r.wasSuccessful() and tests else 1)
"""


def unit_jobs(files):
    """[(file, piece, pieces)], the pieces of the long files first."""
    return sorted(((f, k, UNIT_PIECES.get(f, 1)) for f in files for k in range(UNIT_PIECES.get(f, 1))), key=lambda j: -j[2])


def run_unit():
    unit = sorted(str(p) for p in (TESTS / "unit").glob("*.test.mjs"))
    # Reporter pinned: without a terminal (CI, hooks) node falls back to TAP.
    code, out = run(["node", "--test", "--test-reporter=spec"] + unit, 180)
    m = re.search(r"ℹ pass (\d+)\s+ℹ fail (\d+)", out)
    if code == 0 and m and int(m.group(1)) > 0:
        report("ok", f"unit tests (tests/unit/*.test.mjs): {m.group(1)} passed")
        skip_warning("unit tests", [(n.group(1), n.group(2)) for n in map(NODE_SKIP.match, out.splitlines()) if n])
    else:
        why = [l for l in out.splitlines() if "✖" in l or "Error" in l] or out.strip().splitlines()[-15:]
        report("FAIL", "unit tests:\n" + "\n".join("      " + l for l in why)[:2000])
    # One process per file, the long files in pieces, side by side.
    jobs = unit_jobs(sorted(p.name for p in (TESTS / "unit").glob("test_*.py")))

    def one(job):
        # 180 s: a file alone takes seconds, but every gate on the machine may run beside it.
        # Verbose: one line a test, so a skip names itself and its reason.
        name, k, n = job
        what = ["-c", UNIT_PIECE, str(TESTS / "unit"), name, str(k), str(n)] if n > 1 else ["-m", "unittest", "discover", "-v", "-s", str(TESTS / "unit"), "-p", name]
        return run([sys.executable, "-I", *what], 180)
    with ThreadPoolExecutor(max_workers=max(1, min(len(jobs), os.cpu_count() or 2))) as pool:
        results = [(name if n == 1 else f"{name}, piece {k + 1} of {n}", r) for (name, k, n), r in zip(jobs, pool.map(one, jobs))]
    ran = [re.search(r"^Ran (\d+) tests?", out, re.M) for _, (_, out) in results]
    bad = [(name, out) for (name, (code, out)), m in zip(results, ran) if code or not m]
    skips = [(name, why) for name, (_, out) in results for _, why in python_skips(out)]
    if not bad:
        report("ok", f"python unit tests (tests/unit/test_*.py): {sum(int(m.group(1)) for m in ran) - len(skips)} passed")
    for name, out in bad:
        report("FAIL", f"python unit tests ({name}):\n" + "\n".join("      " + l for l in out.strip().splitlines()[-15:])[:2000])
    skip_warning("python unit tests", skips)


PROBE_SHELL = """import QtQuick
import Quickshell
import "$qs"

ShellRoot {
    Component.onCompleted: DriftSettings.stores
    // Reports once Config holds its $keys keys, DriftSettings its values and Parts the parts a
    // Config reads its declarations from (a quit while Parts still reads parts/ warns), or
    // after 20 s, with what they hold.
    Timer {
        property int left: 400
        interval: 50
        repeat: true
        running: true
        onTriggered: {
            const shared = [DriftSettings.panelOpacity, DriftSettings.cornerScale, DriftSettings.shadow, DriftSettings.dim];
            if (--left > 0 && (Object.keys(Config.conf ?? {}).length < $keys || shared.some(v => v === undefined || v === null) || Parts.list.length === 0))
                return;
            console.log("DRIFT-PROBE " + JSON.stringify(Object.keys(Config.conf)) + " " + JSON.stringify(shared));
            Qt.exit(0);
        }
    }
}
"""


def probe_configs(reg):
    """Load each surface's Config.qml (and through it the kit, settings.js, its defaults.js) in a
    window-less Quickshell: catches a broken link, import or key before the surface reloads."""
    n = 0
    for p in all_parts(reg):
        cfg = SURFACES / p["qs"] / "Config.qml" if p.get("qs") else None
        if not (cfg and cfg.is_file() and p.get("store")):
            continue
        n += 1
        want = sorted(read_defaults(defaults_of(p))[0] or {})
        with tempfile.TemporaryDirectory(prefix="drift-probe-") as tmp:
            os.symlink(cfg, Path(tmp) / "Config.qml")
            for name in ("kit", "parts"):
                os.symlink(SURFACES / p["qs"] / name, Path(tmp) / name)
            (Path(tmp) / "shell.qml").write_text(PROBE_SHELL.replace("$qs", "kit/qs").replace("$keys", str(len(want))))
            with temp_home({}) as env:
                code, out = run(["env", *env, "qs", "-p", str(Path(tmp) / "shell.qml")], 30)
        m = re.search(r"DRIFT-PROBE (\[.*?\]) (\[.*?\])", out)
        errs = [l.strip() for l in out.splitlines() if re.search(RUNTIME_ERRORS + r"|is not a type|not found|unavailable", l)]
        if not m or errs or sorted(json.loads(m.group(1))) != want or None in json.loads(m.group(2)):
            report("FAIL", f"surfaces/{p['qs']}/Config.qml doesn't load cleanly on its own: " + ("; ".join(errs[:3]) or out[-400:]))
    if n:
        report("ok", f"headless config probe: {n} surface Config.qml files load with their defaults")


# A window-less qs on Wayland with the threaded render loop runs its animation clock ~19% fast
# (a 460 ms NumberAnimation ends after 387 ms wall time); the basic loop keeps wall time.
WALL_CLOCK_ENV = {**os.environ, "QSG_RENDER_LOOP": "basic"}


def run_motion():
    with temp_home({}) as env:
        code, out = run(["env", *env, "qs", "-p", str(TESTS / "qml/shell.qml")], 40, env=WALL_CLOCK_ENV)
    headless_result("headless Quickshell tests (Appear, DriftReveal, LaunchPulse, KeepAlive)", out)


def run_calm():
    """"Reduce motion" on the hand-made animations (tests/qml/calm): the dock's bounce, the
    privacy pulse, each beside the same thing with motion."""
    with tempfile.TemporaryDirectory(prefix="drift-calm-") as tmp, temp_home({}) as env:
        os.symlink(KIT, Path(tmp) / "kit")
        os.symlink(PARTS, Path(tmp) / "parts")
        os.symlink(SURFACES / "dock/Bounce.qml", Path(tmp) / "Bounce.qml")
        os.symlink(SURFACES / "dock/WindowDots.qml", Path(tmp) / "WindowDots.qml")
        shutil.copy(TESTS / "qml/calm/shell.qml", Path(tmp) / "shell.qml")
        shutil.copy(TESTS / "qml/TestRun.qml", Path(tmp) / "TestRun.qml")
        code, out = run(["env", *env, "qs", "-p", str(Path(tmp) / "shell.qml")], 40, env=WALL_CLOCK_ENV)
    headless_result("headless Reduce motion (dock bounce, privacy pulse, switch knob)", out)


def run_services():
    # The Weather check reads its IP-lookup answer from a local file.
    auto = TESTS / "qml/weather-auto"
    with temp_home(None) as env:
        code, out = run(["env", *env, "DRIFT_OFFLINE=", "QML_XHR_ALLOW_FILE_READ=1", f"XDG_CONFIG_HOME={auto}/config", f"XDG_STATE_HOME={auto}/state", "qs", "-p", str(TESTS / "qml/services.qml")], 40)
    headless_result("headless kit services (one instance however many bars, stop with the last reference)", out)


def run_new_app():
    """An app installed while a surface runs (tests/qml/newapp): its icon shows without a restart, one
    that comes after its .desktop file too. On a headless sway: offscreen Qt knows no icon folders."""
    with temp_home({}, compositor=True) as env, tempfile.TemporaryDirectory(prefix="drift-newapp-") as tmp:
        home = Path(env[0].split("=", 1)[1])
        apps = home / ".local/share/applications"
        apps.mkdir(parents=True)
        (apps / "zzbroken.desktop").write_text("[Desktop Entry]\nType=Application\nName=zzbroken\nExec=true\nIcon=zzbroken\n")
        # The real one waits for the icon.
        (home / "stubs/inotifywait").unlink()
        os.symlink(KIT, Path(tmp) / "kit")
        shutil.copy(TESTS / "qml/newapp/shell.qml", Path(tmp) / "shell.qml")
        shutil.copy(TESTS / "qml/TestRun.qml", Path(tmp) / "TestRun.qml")
        code, out = run(["env", *env, f"XDG_DATA_HOME={home}/.local/share", "qs", "-p", str(Path(tmp) / "shell.qml")], 90)
    headless_result("headless app icons (an app installed while a surface runs: svg, png, an icon that comes after its app)", out)


# A QML file's own names: its root object's properties, functions and signals (four spaces in).
QML_MEMBER = re.compile(r"^    (?:readonly |required |default )*(?:property \S+|function|signal) (\w+)", re.M)
STAND_IN_ONLY = re.compile(r"^// Stand-in only: (.+)$", re.M)


def qml_names(path):
    """The names `path`'s root object offers: its own, and those of its root type when that is a
    file beside it (Network.qml is a RefCounted: addRef, removeRef)."""
    text = path.read_text()
    names = set(QML_MEMBER.findall(text))
    root = re.search(r"^(\w+) \{", text, re.M)
    base = path.parent / f"{root.group(1)}.qml" if root else None
    if base and base.is_file() and base != path:
        names |= qml_names(base)
    return names


def stand_in_strays(stand_in, real):
    """The names a stand-in has that the real file does not: a property renamed in the
    service would keep a stand-in's test green and break the page. The stand-in's own helpers are
    named on its `// Stand-in only: a, b` line."""
    text = stand_in.read_text()
    own = {n.strip() for m in STAND_IN_ONLY.findall(text) for n in m.split(",")}
    return sorted(set(QML_MEMBER.findall(text)) - qml_names(real) - own)


def run_wifi_prompt():
    """drift · Wi-Fi's password prompt (parts/wifi: SecretAsk, SecretCard) without its window,
    and the join rows of its page, against a stand-in for the Network service (tests/qml/wifi)."""
    strays = stand_in_strays(TESTS / "qml/wifi/Network.qml", KIT / "services/Network.qml")
    if strays:
        report("FAIL", f"headless Wi-Fi: tests/qml/wifi/Network.qml has {', '.join(strays)}, which kit/services/Network.qml "
                       "does not (renamed or gone there? the stand-in follows the service; its own helpers go on its `// Stand-in only:` line)")
    with tempfile.TemporaryDirectory(prefix="drift-wifi-") as tmp, temp_home(None) as env:
        # The kit with the stand-in Network.qml in place of the real one.
        (Path(tmp) / "kit/services").mkdir(parents=True)
        for f in KIT.iterdir():
            if f.name != "services":
                os.symlink(f, Path(tmp) / "kit" / f.name)
        for f in (KIT / "services").iterdir():
            os.symlink(TESTS / "qml/wifi/Network.qml" if f.name == "Network.qml" else f, Path(tmp) / "kit/services" / f.name)
        os.symlink(PARTS, Path(tmp) / "parts")
        # Quick Settings' Wi-Fi page, as the bar has it (it imports qs.bar).
        for f in (SURFACES / "bar").iterdir():
            if f.name not in ("shell.qml", "kit", "parts"):
                os.symlink(f.resolve(), Path(tmp) / f.name)
        for name, what in (("shell.qml", "password prompt (ask, wrong password, enterprise, cancel, queue; no window)"),
                           ("page.qml", "page (join rows, join another network, saved networks, scan, connection details, QR code, captive portal notice)"),
                           ("quicksettings.qml", "Quick Settings page (captive portal row, the cable in use)"),
                           ("scan.qml", "scanning (scanner on while a list is open, on a late adapter and after Wi-Fi comes back, Scan)"),
                           ("qr.qml", "QR code (text on stdin, qrencode missing, a real code)")):
            shutil.copy(TESTS / "qml/wifi" / name, Path(tmp) / name)
            shutil.copy(TESTS / "qml/Shot.qml", Path(tmp) / "Shot.qml")
            shutil.copy(TESTS / "qml/TestRun.qml", Path(tmp) / "TestRun.qml")
            code, out = run(["env", *env, "qs", "-p", str(Path(tmp) / name)], 40)
            headless_result(f"headless Wi-Fi {what}", out)


def run_bluetooth():
    """Bluetooth pairing end to end (tests/qml/bluetooth): the kit's Bluetooth service with the real
    drift-bt-agent, the prompt's state and card, and Quick Settings' Bluetooth page, against
    fake_bluez.py on a bus of its own that stands in for the system bus: never the machine's BlueZ."""
    if not shutil.which("dbus-run-session"):
        report("FAIL", "headless Bluetooth pairing: dbus-run-session missing (package dbus); never run against the system bus")
        return
    # drift-bt-agent's shebang is the system Python (python-gobject from deps.json): the fake uses it too.
    py = "/usr/bin/python3"
    if run([py, "-c", "import gi"])[0] != 0:
        report("WARN", "headless Bluetooth pairing: skipped, python-gobject is not installed (`drift deps`)")
        return
    for name, what in (("shell.qml", "headless Bluetooth pairing (agent against a fake BlueZ: code to type, compare, PIN, code, old PIN, incoming, service, Cancel, timeout, another agent; Quick Settings search and pair; no window)"),
                       ("page.qml", "headless Bluetooth settings page (rename, trust, battery, visible to other devices, Search button; closing stops and hides)")):
        with tempfile.TemporaryDirectory(prefix="drift-bluetooth-") as tmp, temp_home(None) as env:
            # As the bar has them (Quick Settings' page imports qs and qs.bar).
            for f in (SURFACES / "bar").iterdir():
                if f.name != "shell.qml":
                    os.symlink(f.resolve(), Path(tmp) / f.name)
            shutil.copy(TESTS / "qml/bluetooth" / name, Path(tmp) / "shell.qml")
            shutil.copy(TESTS / "qml/TestRun.qml", Path(tmp) / "TestRun.qml")
            shutil.copy(TESTS / "qml/Shot.qml", Path(tmp) / "Shot.qml")
            fake = TESTS / "qml/bluetooth/fake_bluez.py"
            (Path(tmp) / "proc").mkdir()
            (Path(tmp) / "bus.conf").write_text(PRIVATE_BUS)
            # The private bus is the system bus for everything inside: Quickshell, the agent, the fake.
            script = ('export DBUS_SYSTEM_BUS_ADDRESS="$DBUS_SESSION_BUS_ADDRESS"; "$3" "$1" serve & '
                      'n=0; until "$3" "$1" ping 2>/dev/null; do n=$((n+1)); [ $n -gt 100 ] && exit 1; sleep 0.1; done; '
                      'exec qs -p "$2"')
            code, out = run(["dbus-run-session", f"--config-file={tmp}/bus.conf", "--", "env", "-u", "HYPRLAND_INSTANCE_SIGNATURE", *env,
                             f"DRIFT_BT_AGENT={TESTS.parent / 'parts/bluetooth/drift-bt-agent'}", f"DRIFT_FAKE_BLUEZ={fake}",
                             f"DRIFT_BT_AGENT_PROC={tmp}/proc", "DRIFT_BT_AGENT_TIMEOUT=2", "DRIFT_BT_AGENT_RECHECK=1",
                             "sh", "-c", script, "sh", str(fake), str(Path(tmp) / "shell.qml"), py], 90)
        headless_result(what, out, errors=HEADLESS_ERRORS + r"|Traceback")


def run_powerprofiles():
    """Quick Settings' power profile and Quick Settings' battery icon (tests/qml/powerprofiles)
    against fake_power.py on a bus of its own that stands in for the system bus: three profiles with
    a battery that can limit its charging, two without one, no daemon with a battery that cannot.
    Never the machine's power-profiles-daemon or UPower."""
    if not shutil.which("dbus-run-session") or not shutil.which("busctl"):
        report("FAIL", "headless power profiles: dbus-run-session or busctl missing; never run against the system bus")
        return
    # The system Python, as for the Bluetooth fake: python-gobject comes from deps.json.
    py = "/usr/bin/python3"
    if run([py, "-c", "import gi"])[0] != 0:
        report("WARN", "headless power profiles: skipped, python-gobject is not installed (`drift deps`)")
        return
    fake = TESTS / "qml/powerprofiles/fake_power.py"
    # The charge limit: the first battery has one, the second does not.
    for profiles, battery, limit in (("power-saver,balanced,performance", "1", "1"), ("power-saver,balanced", "0", "0"), ("", "1", "0")):
        with tempfile.TemporaryDirectory(prefix="drift-power-") as tmp, temp_home(None) as env:
            for f in (SURFACES / "bar").iterdir():
                if f.name != "shell.qml":
                    os.symlink(f.resolve(), Path(tmp) / f.name)
            shutil.copy(TESTS / "qml/powerprofiles/shell.qml", Path(tmp) / "shell.qml")
            shutil.copy(TESTS / "qml/TestRun.qml", Path(tmp) / "TestRun.qml")
            (Path(tmp) / "bus.conf").write_text(PRIVATE_BUS)
            script = ('export DBUS_SYSTEM_BUS_ADDRESS="$DBUS_SESSION_BUS_ADDRESS"; "$3" "$1" serve & '
                      'n=0; until "$3" "$1" ping 2>/dev/null; do n=$((n+1)); [ $n -gt 100 ] && exit 1; sleep 0.1; done; '
                      'exec qs -p "$2"')
            code, out = run(["dbus-run-session", f"--config-file={tmp}/bus.conf", "--", "env", "-u", "HYPRLAND_INSTANCE_SIGNATURE", *env,
                             f"DRIFT_FAKE_PROFILES={profiles}", f"DRIFT_FAKE_BATTERY={battery}", f"DRIFT_FAKE_CHARGE_LIMIT={limit}", f"DRIFT_FAKE_DEVICES={limit}",
                             "sh", "-c", script, "sh", str(fake), str(Path(tmp) / "shell.qml"), py], 60)
        what = f"headless power profiles ({len([p for p in profiles.split(',') if p])} profiles, {'battery' if battery == '1' else 'no battery'})"
        headless_result(what, out, errors=HEADLESS_ERRORS + r"|Traceback")


def headless_result(name, out, errors=None, ignore=None):
    """One headless run's verdict from its output: ok only when its test shell printed a result
    with at least one passed check and none failed, and no line of the run reads as an error that
    happened while it ran (`errors`, HEADLESS_ERRORS by default; lines matching `ignore`, NO_DAEMON
    by default, do not count). A shell that quits before its first check prints pass=0."""
    errors = HEADLESS_ERRORS if errors is None else errors
    ignore = NO_DAEMON if ignore is None else ignore
    short = name.split(" (")[0]
    m = re.search(r"DRIFT-TEST RESULT pass=(\d+) fail=(\d+)", out)
    errs = [l.strip() for l in out.splitlines() if re.search(errors, l) and not (ignore and re.search(ignore, l))
            and not (KNOWN_LOOP and re.search(KNOWN_LOOP, l))]
    if not m or m.group(2) != "0":
        lines = [l.split("DRIFT-TEST ", 1)[1] for l in out.splitlines() if "DRIFT-TEST" in l]
        report("FAIL", f"{name}: " + ("; ".join(lines + errs[:5]) or out[-500:]))
    elif errs:
        report("FAIL", f"{short}: runtime errors: " + "; ".join(errs[:4]))
    elif m.group(1) == "0":
        report("FAIL", f"{short}: no check ran (pass=0 fail=0): the test shell ended before its first check")
    else:
        report("ok", f"{name}: {m.group(1)} passed")


# The tests' own compositor: sway on wlroots' headless backend. No DRM, no input devices, no
# seat (WLR_LIBINPUT_NO_DEVICES, the pixman renderer: it opens nothing under /dev/dri), no Xwayland
# (that would take an X display in /tmp/.X11-unix), no session bus; its sockets are in its own runtime
# dir. Checked on a laptop: nothing showed on the desktop, no device was opened.
SWAY_ENV = {"WLR_BACKENDS": "headless", "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "pixman", "LIBSEAT_BACKEND": "noop"}
SWAY_DROP = ("WAYLAND_DISPLAY", "WAYLAND_SOCKET", "DISPLAY", "HYPRLAND_INSTANCE_SIGNATURE", "SWAYSOCK", "I3SOCK")


@contextmanager
def headless_sway(home, more="", renderer="pixman"):
    """A headless sway for one temp home: yields the absolute path of its Wayland socket, None when it
    does not start (reported as a FAIL). Ended with its process group whatever happens; it also gets
    SIGTERM if the test run itself dies (setpriv --pdeathsig). `more`: lines for its config;
    `renderer` gles2: on the graphics card, for a client that hands over its buffers (a nested Hyprland)."""
    if not shutil.which("sway"):
        report("FAIL", "headless compositor: sway missing (drift deps); the window compile checks need it")
        yield None
        return
    # A Wayland socket path has a limit (108 bytes); a long TMPDIR gets a folder in /tmp.
    run_dir = Path(home) / "wl" if len(home) < 80 else Path(tempfile.mkdtemp(prefix="drift-wl-", dir="/tmp"))
    run_dir.mkdir(mode=0o700, exist_ok=True)
    conf = Path(home) / "sway.conf"
    conf.write_text("xwayland disable\n" + more)
    env = {k: v for k, v in os.environ.items() if k not in SWAY_DROP}
    env.update(SWAY_ENV, WLR_RENDERER=renderer, XDG_RUNTIME_DIR=str(run_dir), HOME=home, XDG_CONFIG_HOME=home + "/.config",
               DBUS_SESSION_BUS_ADDRESS=f"unix:path={home}/no-session-bus")
    death = ["setpriv", "--pdeathsig", "TERM"] if shutil.which("setpriv") else []
    log = Path(home) / "sway.log"
    with open(log, "w") as out:
        # No core file (a crash raises no dialog either way: no pipe in core_pattern needed).
        proc = subprocess.Popen(["sh", "-c", 'ulimit -c 0; exec "$@"', "sh", *death, "sway", "-c", str(conf)],
                                env=env, cwd=home, stdin=subprocess.DEVNULL, stdout=out, stderr=subprocess.STDOUT,
                                start_new_session=True)
    try:
        sock = None
        end = time.monotonic() + 10
        while time.monotonic() < end and proc.poll() is None:
            sock = next((p for p in run_dir.glob("wayland-*") if not p.name.endswith(".lock")), None)
            if sock:
                break
            time.sleep(0.01)
        if not sock:
            report("FAIL", "headless compositor: sway did not start: " + " | ".join(log.read_text().strip().splitlines()[-4:]))
        yield str(sock) if sock else None
    finally:
        for sig, wait in ((15, 3), (9, 3)):
            try:
                os.killpg(proc.pid, sig)
            except ProcessLookupError:
                break
            try:
                proc.wait(wait)
                break
            except subprocess.TimeoutExpired:
                pass
        if not run_dir.is_relative_to(home):
            shutil.rmtree(run_dir, ignore_errors=True)


@contextmanager
def temp_home(settings, compositor=False):
    """HOME= and XDG_CONFIG_HOME= arguments for `env`: ~/.config/drift/settings.json with
    `settings` (None: no file, only the folder), nothing else. Offscreen, with no display to reach,
    unless `compositor`: only the suites that check a surface with its layer-shell window compiles
    (bar, clipboard, osd, polkit, power). Quickshell has those types only on a Wayland connection, so
    they get a headless sway of their own, never the session's display."""
    with tempfile.TemporaryDirectory(prefix="drift-home-") as home:
        # As `drift install` leaves it: the folder the settings store is watched in.
        (Path(home) / ".config/drift").mkdir(parents=True)
        if settings is not None:
            (Path(home) / ".config/drift/settings.json").write_text(json.dumps({"$version": 1, **settings}))
        # Hand-installed fonts (Manrope) live in the real HOME; without them text is measured in
        # a fallback font and the time's colon check proves nothing.
        fonts = Path.home() / ".local/share/fonts"
        if fonts.is_dir():
            (Path(home) / ".local/share").mkdir(parents=True)
            os.symlink(fonts, Path(home) / ".local/share/fonts")
        # No test may reach the running desktop: the settings app's wallpaper pick would go to the
        # live shell and leave it showing a picture from a temp folder.
        stubs = Path(home) / "stubs"
        stubs.mkdir()
        # loginctl would lock the real session; systemd-inhibit (keep awake) holds until stopped;
        # systemctl and nmcli would switch real services (the night light tile) and VPNs; pw-play
        # would ring the alarm out loud.
        # lsblk: a drive of its own, the machine may have none mounted (a container).
        disk = {"path": "/dev/nvme9n1p1", "pkname": "nvme9n1", "type": "part", "rota": False, "model": None, "tran": "nvme", "fstype": "ext4",
                "label": None, "uuid": "0-test", "mountpoints": ["/"], "fssize": "500000000000", "fsused": "440000000000", "fsavail": "60000000000"}
        for name, text in {"lsblk": f"echo '{json.dumps({'blockdevices': [disk]})}'",
                           "loginctl": 'echo "loginctl $*" >>"$HOME/calls.log"',
                           "systemctl": 'echo "systemctl $*" >>"$HOME/calls.log"',
                           "nmcli": 'echo "nmcli $*" >>"$HOME/calls.log"',
                           "pw-play": 'echo "pw-play $*" >>"$HOME/calls.log"',
                           "systemd-inhibit": 'echo "systemd-inhibit $*" >>"$HOME/calls.log"; exec sleep infinity',
                           # The Privacy service's camera check: the machine's webcam is never "in use" here.
                           "fuser": "exit 1",
                           "inotifywait": "exec sleep infinity"}.items():
            (stubs / name).write_text(f"#!/bin/sh\n{text}\n")
            (stubs / name).chmod(0o755)
        # Pages and widgets open settings with ~/.local/bin/drift settings <id>.
        (Path(home) / ".local/bin").mkdir(parents=True, exist_ok=True)
        # dd, not echo: `settings keep -- <json>` and `settings stamp` run at the same moment, and bash's
        # echo writes a text of several lines line by line, so one call landed inside the other.
        # dd reads it all and writes it once, whatever its size (up to 1 MiB).
        (Path(home) / ".local/bin/drift").write_text(
            '#!/bin/sh\nprintf \'%s\\n\' "drift $*" | dd bs=1M iflag=fullblock status=none >>"$HOME/calls.log"\n')
        (Path(home) / ".local/bin/drift").chmod(0o755)
        # No system bus: Bluetooth and NetworkManager are switched over it. The bar's list talks to
        # a drift-notifications of the test's own (or none), never the desktop's. No PipeWire and no
        # Hyprland: what the machine records, plays or shows at the moment (a call holding the
        # microphone added a privacy pill to the bar under test) must not change a result.
        # DRIFT_OFFLINE: no weather download, no lookup of the location (kit/services/Weather.qml).
        # QS_APP_ID: "Run check" in the settings app hands its own id down, and every qs under test
        # then warns that the portal has no app info for it (false Config.qml fails).
        # No compositor either: qs draws offscreen, and anything that still asks for the
        # session's Wayland or X display (wl-copy, a Qt app a suite starts) finds a socket that is not
        # there. Not unset: libwayland falls back to wayland-0, the desktop's own socket.
        # With `compositor`, the suite reaches only its own headless sway instead.
        display = ["QT_QPA_PLATFORM=offscreen", f"WAYLAND_DISPLAY={home}/no-wayland", "DISPLAY="]
        # HyprQuery's socket answers with a suite's own hyprctl stand-in in stubs/.
        hypr = Path(home) / "hypr.sock"
        # HOME stays first and PATH last: suites read them from there.
        with hypr_socket(hypr, stubs, home), (headless_sway(home) if compositor else nullcontext()) as sock:
            if sock:
                display = ["QT_QPA_PLATFORM=wayland", f"WAYLAND_DISPLAY={sock}", "DISPLAY="]
            yield ["HOME=" + home, f"DRIFT_HYPR_SOCKET={hypr}", "XDG_CONFIG_HOME=" + home + "/.config", f"DRIFT_NOTIFICATIONS_SOCKET={home}/notifications.sock",
                   f"DBUS_SYSTEM_BUS_ADDRESS=unix:path={home}/no-system-bus", f"PIPEWIRE_REMOTE={home}/no-pipewire", *display,
                   "HYPRLAND_INSTANCE_SIGNATURE=", "QS_APP_ID=", "DRIFT_OFFLINE=1", f"PATH={stubs}:{os.environ['PATH']}"]


def run_shell_tests(reg):
    """Settings read live, from a QML file outside the repo that reaches the kit two levels up."""
    with temp_home({"driftTest": {"bold": False, "count": "3"}}) as env, tempfile.TemporaryDirectory(prefix="drift-outside-") as tmp:
        # A file in its own folder, the kit two levels up.
        outside = Path(tmp) / "plugins/outside.qml"
        outside.parent.mkdir()
        shutil.copy(TESTS / "qml/outside.qml", outside)
        os.symlink(KIT, Path(tmp) / "kit")
        # session.json there from the start, as on a desktop that has run once.
        home = Path(next(e for e in env if e.startswith("HOME="))[5:])
        (home / ".local/state/drift").mkdir(parents=True, exist_ok=True)
        (home / ".local/state/drift/session.json").write_text("{}\n")
        code, out = run(["env", *env, f"DRIFT_OUTSIDE={outside}", "qs", "-p", str(TESTS / "qml/settings.qml")], 40)
    headless_result("headless settings (live read)", out)




def run_barhost(reg):
    """Every widget part in a bare host (tests/qml/barhost): kit and parts linked in as a
    surface has them."""
    # One location set by hand (drift · Region & Location): weather, sky and ISS read it.
    region = {"driftRegion": {"latitude": "52.52", "longitude": "13.4", "elevation": "300"}}
    with tempfile.TemporaryDirectory(prefix="drift-barhost-") as tmp, temp_home(region) as env:
        shutil.copytree(TESTS / "qml/barhost", tmp, dirs_exist_ok=True)
        shutil.copy(TESTS / "qml/TestRun.qml", Path(tmp) / "TestRun.qml")
        os.symlink(KIT, Path(tmp) / "kit")
        os.symlink(PARTS, Path(tmp) / "parts")
        code, out = run(["env", *env, "qs", "-p", str(Path(tmp) / "shell.qml")], 40)
    # It hosts no bar and no notifications folder: the scanner's notes on those imports are no error
    # here. Otherwise the pattern of every headless run (a required property left unset too).
    headless_result("headless Drift host (every widget part)", out, ignore=NO_DAEMON + r"|Ignoring unresolvable import .* from .*/Widget\.qml")
    run_noplace()


@contextmanager
def asked_server():
    """A web server on this computer for a suite: (its address, [(path, user agent)] as they come). It
    answers the location lookup and MET Norway's forecast, anything else with 404."""
    now = time.strftime("%Y-%m-%dT%H:00:00Z", time.gmtime())
    details = {"air_temperature": 4.0, "relative_humidity": 80.0, "wind_speed": 3.0}
    answers = {"/lookup": {"loc": "12.5,34.25"},
               "/metno": {"properties": {"timeseries": [{"time": now, "data": {"instant": {"details": details}, "next_1_hours": {"summary": {"symbol_code": "cloudy"}, "details": {}}}}]}}}
    asked = []

    class Answers(BaseHTTPRequestHandler):
        def do_GET(self):
            asked.append((self.path, self.headers.get("User-Agent")))
            body = json.dumps(answers.get(self.path, {})).encode()
            self.send_response(200 if self.path in answers else 404)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def log_message(self, *_):
            pass
    server = ThreadingHTTPServer(("127.0.0.1", 0), Answers)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        yield f"http://127.0.0.1:{server.server_port}", asked
    finally:
        server.shutdown()
        server.server_close()


def run_noplace():
    """Weather & Moon on a new home, no place and the lookup off (tests/qml/barhost/noplace.qml): the
    first request the stand-in server sees is the shell's own mark, so none came before it."""
    with tempfile.TemporaryDirectory(prefix="drift-noplace-") as tmp, temp_home({}) as env, asked_server() as (address, asked):
        shutil.copytree(TESTS / "qml/barhost", tmp, dirs_exist_ok=True)
        shutil.copy(TESTS / "qml/TestRun.qml", Path(tmp) / "TestRun.qml")
        os.symlink(KIT, Path(tmp) / "kit")
        os.symlink(PARTS, Path(tmp) / "parts")
        code, out = run(["env", *env, "DRIFT_OFFLINE=", f"DRIFT_TEST_SERVER={address}", "qs", "-p", str(Path(tmp) / "noplace.qml")], 40)
    headless_result("headless Weather & Moon without a place", out)
    paths = [p for p, _ in asked]
    if paths[:1] != ["/mark"] or not {"/lookup", "/metno", "/iss"} <= set(paths):
        report("FAIL", f"Weather & Moon without a place asked for something before the mark, or nothing once switched on: {paths}")
    elif {a for p, a in asked if p != "/mark"} != {USER_AGENT}:
        report("FAIL", f"Weather & Moon: a request without Drift's user agent: {asked}")
    else:
        report("ok", "Weather & Moon without a place: no request; with the lookup on, each under Drift's user agent")


@contextmanager
def bar_files():
    """A folder with every file of surfaces/bar linked in (not its shell.qml), tests/qml/bar and TestRun.qml copied."""
    with tempfile.TemporaryDirectory(prefix="drift-bar-") as tmp:
        for f in (SURFACES / "bar").iterdir():
            if f.name != "shell.qml":
                os.symlink(f.resolve(), Path(tmp) / f.name)
        for f in (TESTS / "qml/bar").iterdir():
            shutil.copy(f, Path(tmp) / f.name)
        shutil.copy(TESTS / "qml/TestRun.qml", Path(tmp) / "TestRun.qml")
        yield Path(tmp)


def bar_plugins(reg):
    return ",".join(p["store"] for p in all_parts(reg) if p.get("store"))


def stand_in_drive(env):
    """A drive of the test's own for Disk Space, whatever the machine has (a container: none mounted)."""
    lsblk = Path(env[-1].split("=", 1)[1].split(":", 1)[0]) / "lsblk"
    lsblk.write_text("#!/bin/sh\necho '" + json.dumps({"blockdevices": [
        {"path": "/dev/sda1", "pkname": "sda", "type": "part", "rota": False, "model": None, "tran": None, "fstype": "ext4", "label": None,
         "uuid": "1", "mountpoints": ["/"], "fssize": 500 * 10**9, "fsused": 490 * 10**9, "fsavail": 10 * 10**9}]}) + "'\n")
    lsblk.chmod(0o755)


def run_bar(reg):
    """The Drift bar's content without its windows (tests/qml/bar): a layout without the tray (it
    would register on the session bus). Its other runs are suites of their own, so they run side by
    side: barnarrow, bardefault, barseparators, barbaseline<size>."""
    with bar_files() as tmp:
        # A layout stored by an older version (widget ids, the bar drew a separator between groups) as
        # `drift migrate` turned it into items earlier: the test checks it looks as it did.
        layout = layouts()["before148"]
        with temp_home(layout, compositor=True) as env:
            stand_in_drive(env)
            # The drop-in template as a user's widget.
            hello = Path(env[0].split("=", 1)[1]) / ".config/drift/widgets/hello"
            shutil.copytree(TESTS.parent / "templates/drop-in", hello)
            # An alarm set before this bar started.
            state = Path(env[0].split("=", 1)[1]) / ".local/state"
            (state / "drift/bar").mkdir(parents=True)
            (state / "drift/bar/alarm.json").write_text(json.dumps({"at": 375, "due": int(time.time() * 1000) + 3600000}))
            # Out of Hyprland's reach: keep awake signals drift · OSD through it.
            code, out = run(["env", "-u", "HYPRLAND_INSTANCE_SIGNATURE", *env, f"XDG_STATE_HOME={state}", f"DRIFT_PLUGINS={bar_plugins(reg)}", "qs", "-p", str(tmp / "shell.qml")], 60)
            calls = Path(env[0].split("=", 1)[1]) / "calls.log"
            if not re.search(r"systemctl --user (start|stop) drift-night-light", calls.read_text() if calls.exists() else ""):
                report("FAIL", "headless Drift bar: the night light tile's tap did not reach the systemctl stand-in")
            if "alarm-clock-elapsed.oga" not in (calls.read_text() if calls.exists() else ""):
                report("FAIL", "headless Drift bar: the due alarm did not reach the pw-play stand-in")
    headless_result("headless Drift bar (strip, slots, popouts; no windows)", out)


def run_bar_laptop(reg, test, extra=None):
    """A laptop's layout (and `extra` settings) in tests/qml/bar/<test>, offscreen, with the
    drop-in labelled "Tray", about as wide as the tray with two icons."""
    laptop = layouts()["laptop"]
    for store, values in (extra or {}).items():
        laptop.setdefault(store, {}).update(values)
    with bar_files() as tmp, temp_home(laptop) as env:
        shutil.copytree(TESTS.parent / "templates/drop-in", Path(env[0].split("=", 1)[1]) / ".config/drift/widgets/hello")
        return run(["env", "-u", "HYPRLAND_INSTANCE_SIGNATURE", *env, f"DRIFT_PLUGINS={bar_plugins(reg)}", "QT_QPA_PLATFORM=offscreen", "qs", "-p", str(tmp / test)], 60)[1]


def run_examples(reg, shot_dir=None):
    """examples/widgets as a user's own widgets, copied by `drift new drop-in … --from` as docs/WIDGETS.md
    says: on the bar and doing what each is for (tests/qml/examples/bar.qml), and their settings pages
    in the settings app (settings.qml). Offscreen."""
    ids = sorted(d.name for d in EXAMPLES.iterdir() if d.is_dir())
    shot = [f"DRIFT_SHOT={shot_dir}"] if shot_dir else []

    def copied(env):
        for i in ids:
            code, out = run(["env", *env, str(REPO / "bin/drift"), "new", "drop-in", i, "--from", i])
            if code != 0:
                report("FAIL", f"drift new drop-in {i} --from {i}: {out.strip()[-300:]}")

    layout = layouts()["examples"]
    with bar_files() as tmp, temp_home({"driftBar": layout}) as env:
        copied(env)
        shutil.copy(TESTS / "qml/examples/bar.qml", tmp / "examples.qml")
        code, out = run(["env", "-u", "HYPRLAND_INSTANCE_SIGNATURE", *env, *shot, f"DRIFT_PLUGINS={bar_plugins(reg)}", "qs", "-p", str(tmp / "examples.qml")], 90)
    headless_result("example widgets on the bar (each one's pill, popout and what it does)", out)
    with tempfile.TemporaryDirectory(prefix="drift-settings-") as tmp, temp_home({"driftBar": layout}) as env:
        copied(env)
        for f in (SURFACES / "settings").iterdir():
            if f.name != "shell.qml":
                os.symlink(f.resolve(), Path(tmp) / f.name)
        shutil.copy(TESTS / "qml/examples/settings.qml", Path(tmp) / "examples.qml")
        shutil.copy(TESTS / "qml/TestRun.qml", Path(tmp) / "TestRun.qml")
        code, out = run(["env", *env, *shot, f"DRIFT_HOME={env[0].split('=', 1)[1]}", "qs", "-p", str(Path(tmp) / "examples.qml")], 90)
    headless_result("example widgets' settings pages (defaults, a row of each saved)", out, errors=HEADLESS_ERRORS + r"|Cannot assign")


def popout_widgets(reg):
    """The built-in widgets with a popout: a `popout: Component { }` in their Widget.qml, as lint
    reads it (POPOUT_BLOCK), the one definition."""
    return [p["id"] for p in reg["parts"] if p["kind"] == "widget" and POPOUT_BLOCK.search((PARTS / p["id"] / "Widget.qml").read_text())]


# The bar Sizes and scales the layout suites run at, and the fixture monitors of each run.
LAYOUT_RUNS = [(size, scale, mons) for (size, scale), mons in zip([(z, c) for c in ("1", "2") for z in ("small", "normal", "large")],
                                                                   ["monitors-1.json", "monitors-3.json", "monitors-0.json"] * 2)]


def run_popout_layout(reg, scale):
    """Every bar popout laid out on real-shaped content (tests/qml/surfacelayout/popouts.qml),
    at each bar Size of LAYOUT_RUNS with that `scale`, on the fixture monitors (tests/fixtures/real)."""
    if not shutil.which("dbus-run-session"):
        report("FAIL", "headless popout layout: dbus-run-session missing (package dbus); never run against the session bus")
        return
    ids = popout_widgets(reg)
    fixtures = TESTS / "fixtures/real"
    # Quick Settings' power profiles from the powerprofiles suite's fake on a bus of the run's own that
    # stands in for the system bus: three profiles and a battery, as a laptop has.
    # The system Python, as there: python-gobject comes from deps.json.
    py = "/usr/bin/python3"
    script = ('export DBUS_SYSTEM_BUS_ADDRESS="$DBUS_SESSION_BUS_ADDRESS"; "$3" "$1" serve & '
              'n=0; until "$3" "$1" ping 2>/dev/null; do n=$((n+1)); [ $n -gt 100 ] && exit 1; sleep 0.1; done; '
              'exec qs -p "$2"')
    for size, _, mons in (r for r in LAYOUT_RUNS if r[1] == scale):
        laptop = layouts()["laptop"]
        laptop.setdefault("driftBar", {}).update({"leftItems": "", "centerItems": "", "rightItems": list(ids), "size": size})
        laptop.setdefault("driftPerformanceMonitor", {}).update({"cpuShow": "always", "ramShow": "always", "showTopApp": True})  # its popout opens with rows
        with bar_files() as tmp, temp_home(laptop) as env:
            for name in ("popouts.qml", "layout.js", "LayoutCheck.qml"):
                shutil.copy(TESTS / "qml/surfacelayout" / name, tmp / name)
            shutil.copy(TESTS / "qml/TestRun.qml", tmp / "TestRun.qml")
            stubs = Path(env[-1].split("=", 1)[1].split(":", 1)[0])
            shutil.copy(fixtures / "hyprctl", stubs / "hyprctl")
            (tmp / "bus.conf").write_text(PRIVATE_BUS)
            out = run(["dbus-run-session", f"--config-file={tmp}/bus.conf", "--", "env", "-u", "HYPRLAND_INSTANCE_SIGNATURE", *env,
                       f"DRIFT_PLUGINS={bar_plugins(reg)}", "QT_QPA_PLATFORM=offscreen", f"QT_SCALE_FACTOR={scale}", f"DRIFT_LAYOUT_SIZE={size}",
                       f"DRIFT_POPOUTS={','.join(ids)}",
                       f"DRIFT_FIXTURES={fixtures}", f"DRIFT_FIXTURE_MONITORS={fixtures / mons}",
                       "DRIFT_FAKE_PROFILES=power-saver,balanced,performance", "DRIFT_FAKE_BATTERY=1", "DRIFT_FAKE_CHARGE_LIMIT=1", "DRIFT_FAKE_DEVICES=1",
                       "sh", "-c", script, "sh", str(TESTS / "qml/powerprofiles/fake_power.py"), str(tmp / "popouts.qml"), py], 90)[1]
        headless_result(f"headless popout layout at {size}, scale {scale} (every bar popout, Quick Settings' pages and the notification list on real-shaped content, {mons})", out)


def run_surface_layouts(scale):
    """The surfaces laid out on real-shaped content (tests/qml/surfacelayout/<name>.qml)
    at QT_SCALE_FACTOR `scale`, one run each of SURFACE_LAYOUTS (each goes through its sizes)."""
    fixtures = TESTS / "fixtures/real"
    here = TESTS / "qml/surfacelayout"
    c = {"here": here, "files": (here / "layout.js", here / "LayoutCheck.qml"),
         "env": (f"QT_SCALE_FACTOR={scale}", f"DRIFT_FIXTURES={fixtures}"),
         "titles": json.loads((fixtures / "window-titles.json").read_text()),
         "gl": NO_DAEMON + r"|quickshell\.wayland\.buffer\.dmabuf.*No GL context", "scale": scale}
    for name, lay in SURFACE_LAYOUTS.items():
        if name == "prompts" or (SURFACES / name).is_dir():
            lay(c)


def layout_launcher(c):
    run_three_monitors("launcher", f"headless launcher layout at scale {c['scale']} (Small, Normal, Large: the empty search, results with real-shaped apps and settings pages)",
                       launcher_stubs, c["env"], stand_in=("LauncherWindow.qml",), hypr=LAUNCHER_HYPR, ignore=c["gl"], test=c["here"] / "launcher.qml", files=c["files"])


def many_windows(titles):
    """The switcher's Hyprland with a window per real title, twice over, on DP-9's workspace 11."""
    return {**SWITCHER_HYPR, "clients": SWITCHER_HYPR["clients"] + [
        {"address": f"0xc{i}", "mapped": True, "hidden": False, "monitor": 1, "workspace": {"id": 11, "name": "11"}, "class": f"app{i}",
         "title": t, "pid": 0, "size": [1200, 800], "at": [0, 0], "focusHistoryID": 10 + i} for i, t in enumerate(titles * 2)]}


def layout_switcher(c):
    run_three_monitors("switcher", f"headless switcher layout at scale {c['scale']} (Small, Normal, Large: cells titled like real windows)",
                       extra_env=c["env"], stand_in=("Switcher.qml",), hypr=many_windows(c["titles"]), ignore=c["gl"], test=c["here"] / "switcher.qml", files=c["files"])


def layout_clipboard(c):
    def clipboard_stubs(d):
        # cliphist's list: what was copied, shaped like the real window titles (one line each).
        lines = "".join(f"{i + 1}\t{' '.join(t.split())}\n" for i, t in enumerate((c["titles"] * 2)[::-1]) if t)
        (d / "cliphist").write_text(f"#!/bin/sh\ncase \"$1\" in\nlist) cat <<'EOF'\n{lines}EOF\n;;\ndecode) printf x ;;\nesac\n")
        (d / "cliphist").chmod(0o755)
        for name in ("hyprctl", "systemctl", "systemd-run"):
            shutil.copy(TESTS / "qml/clipboard/stub", d / name)
    run_three_monitors("clipboard", f"headless clipboard layout at scale {c['scale']} (Small, Normal, Large: a history of real-shaped text)",
                       clipboard_stubs, c["env"], test=c["here"] / "clipboard.qml", files=c["files"])


def layout_power(c):
    run_three_monitors("power", f"headless power menu layout at scale {c['scale']} (actions with real apps blocking, the question, the windows left open)",
                       power_stubs, c["env"] + ("DRIFT_LOCKER=drift-test-locker",), test=c["here"] / "power.qml", files=c["files"])


def layout_osd(c):
    with tempfile.TemporaryDirectory(prefix="drift-osdlayout-") as tmp, temp_home({}) as home_env:
        for f in (SURFACES / "osd").iterdir():
            if f.name != "shell.qml":
                os.symlink(f.resolve(), Path(tmp) / f.name)
        shutil.copy(c["here"] / "osd.qml", Path(tmp) / "shell.qml")
        for f in c["files"] + (TESTS / "qml/TestRun.qml",):
            shutil.copy(f, Path(tmp) / f.name)
        code, out = run(["env", "-u", "WAYLAND_DISPLAY", "-u", "DISPLAY", *home_env, *c["env"], "QT_QPA_PLATFORM=offscreen", "qs", "-p", str(Path(tmp) / "shell.qml")], 60)
    headless_result(f"headless OSD layout at scale {c['scale']} (Small, Normal, Large: volume, muted, brightness, a lock key, players named like real windows)", out)


def layout_dock(c):
    # DP-9: twelve apps, one with twelve windows (a two-digit count), nothing covering the dock.
    apps = ["firefox", "org.gnome.Nautilus", "code", "com.mitchellh.ghostty", "thunderbird", "org.gnome.Calendar",
            "org.keepassxc.KeePassXC", "steam", "obsidian", "gimp", "libreoffice-writer", "signal"]
    hypr = {**DOCK_HYPR, "clients": DOCK_HYPR["clients"] + [
        {"address": f"0xe{i}", "mapped": True, "hidden": False, "monitor": 1, "workspace": {"id": 11, "name": "11"}, "class": apps[min(i, 11) if i < 12 else 0],
         "title": c["titles"][i % len(c["titles"])], "pid": 0, "at": [2660, 100], "size": [400, 300], "focusHistoryID": 20 + i, "fullscreen": 0, "floating": True}
        for i in range(23)]}
    run_three_monitors("dock", f"headless dock layout at scale {c['scale']} (48, 128, 160 px icons: twelve apps, a two-digit count)",
                       extra_env=c["env"], stand_in=("Dock.qml",), hypr=hypr, ignore=NO_DAEMON + r"|not previously tracked|hyprland-toplevel-mapping",
                       test=c["here"] / "dock.qml", files=c["files"])


def layout_overview(c):
    # DP-9: six workspaces named like real windows, each with windows titled so.
    names = [t for t in c["titles"] if t][:6]
    hypr = many_windows(c["titles"])
    hypr["workspaces"] = [w for w in hypr["workspaces"] if w["monitor"] != "DP-9"] + [
        {"id": 11 + i, "name": n, "monitor": "DP-9", "monitorID": 1, "windows": 2} for i, n in enumerate(names)]
    hypr["clients"] = [w for w in hypr["clients"] if w["monitor"] != 1] + [
        {"address": f"0xf{i}{j}", "mapped": True, "hidden": False, "monitor": 1, "workspace": {"id": 11 + i, "name": n}, "class": f"app{j}",
         "title": n, "pid": 0, "size": [1200, 800], "at": [2560 + 100 * j, 100 * j], "focusHistoryID": 10 + 2 * i + j}
        for i, n in enumerate(names) for j in range(2)]
    run_three_monitors("overview", f"headless overview layout at scale {c['scale']} (cards at 15, 30, 45 %: workspaces and windows named like real windows)",
                       extra_env=c["env"], stand_in=("Overview.qml",), hypr=hypr, ignore=c["gl"], test=c["here"] / "overview.qml", files=c["files"])


def layout_prompts(c):
    # The Wi-Fi and Bluetooth prompt cards (parts/wifi, parts/bluetooth): no surface of their own.
    with tempfile.TemporaryDirectory(prefix="drift-promptlayout-") as tmp, temp_home({}) as home_env:
        os.symlink(KIT, Path(tmp) / "kit")
        os.symlink(PARTS, Path(tmp) / "parts")
        shutil.copy(c["here"] / "prompts.qml", Path(tmp) / "shell.qml")
        for f in c["files"] + (TESTS / "qml/TestRun.qml",):
            shutil.copy(f, Path(tmp) / f.name)
        code, out = run(["env", "-u", "WAYLAND_DISPLAY", "-u", "DISPLAY", *home_env, *c["env"], "QT_QPA_PLATFORM=offscreen", "qs", "-p", str(Path(tmp) / "shell.qml")], 90)
    headless_result(f"headless prompt card layout at scale {c['scale']} (the Wi-Fi password card and the Bluetooth pairing card in every kind, names like real windows)", out)


# The layout runs of run_surface_layouts, by the surfaces/ folder they lay out (one list):
# an edit of that folder runs surfacelayout too (LAYOUT_SURFACES). "prompts" are parts/wifi's and
# parts/bluetooth's cards, which prompts.qml imports (the push gate finds them by that import).
SURFACE_LAYOUTS = {"launcher": layout_launcher, "switcher": layout_switcher, "clipboard": layout_clipboard, "power": layout_power,
                   "osd": layout_osd, "dock": layout_dock, "overview": layout_overview,
                   "prompts": layout_prompts}


GB = 10 ** 9


def run_bar_default(reg):
    """The default layout on a computer with a graphics card and a second, nearly full drive, at five
    screen widths (tests/qml/bar/defaultbar.qml). nvidia-smi and lsblk are stand-ins."""
    def drive(path, mount, used):
        return {"path": path, "pkname": None, "type": "part", "rota": False, "model": "Disk", "tran": "nvme", "fstype": "ext4", "label": mount.strip("/"),
                "uuid": path, "mountpoints": [mount], "fssize": 1000 * GB, "fsused": used * GB, "fsavail": (1000 - used) * GB}
    drives = {"blockdevices": [drive("/dev/a1", "/", 400), drive("/dev/b1", "/games", 940)]}
    # Without a session bus: what plays or sits in the tray on this machine is no part of it.
    with bar_files() as tmp, temp_home({}) as env:
        for name, text in {"nvidia-smi": "while :; do echo '12, 2976, 10240, 55, 0x220610DE, Card'; sleep 2; done",
                           "lsblk": f"cat <<'E'\n{json.dumps(drives)}\nE"}.items():
            stub = Path(env[0].split("=", 1)[1]) / "stubs" / name
            stub.parent.mkdir(exist_ok=True)
            stub.write_text(f"#!/bin/sh\n{text}\n")
            stub.chmod(0o755)
        env.insert(1, f"DBUS_SESSION_BUS_ADDRESS=unix:path={tmp}/no-session-bus")
        out = run(["env", "-u", "HYPRLAND_INSTANCE_SIGNATURE", *env, f"DRIFT_PLUGINS={bar_plugins(reg)}", "qs", "-p", str(tmp / "defaultbar.qml")], 60)[1]
    headless_result("headless default bar (2560, 1920, 1440, 1366, 1280 px, a graphics card, a full drive: folds, nothing left out that has room)", out)


def run_bar_narrow(reg):
    """Narrow bars (tests/qml/bar/narrow.qml): a laptop's layout on four bar widths."""
    headless_result("headless narrow bars (a laptop's layout at 2560, 2250, 1920, 1280 px: folds, no overlap, colon centred)", run_bar_laptop(reg, "narrow.qml"))


def run_bar_busy(reg):
    """Widgets that show only while busy (tests/qml/bar/busy.qml): an open popout holds them."""
    headless_result("headless busy widgets (Performance Monitor, Network Traffic, Disk Space: an open popout holds the pill, closed it hides)", run_bar_laptop(reg, "busy.qml"))


def run_bar_separators(reg):
    """Separators (tests/qml/bar/separators.qml): a laptop's right zone, its three widgets
    that come and go switched by hand (their thresholds out of reach of the machine)."""
    headless_result("headless bar separators (a laptop's right zone, its widgets coming and going in every order: no two dots side by side)",
                    run_bar_laptop(reg, "separators.qml", layouts()["laptopSeparators"]))


def run_bar_keys(reg):
    """Popouts with the keyboard (tests/qml/bar/keys.qml): every built-in widget with a popout
    in one bar, offscreen; Tab reaches every button and row of each popout, the blocks take Enter."""
    ids = popout_widgets(reg)
    out = run_bar_laptop(reg, "keys.qml", {"driftBar": {"leftItems": "", "centerItems": "", "rightItems": list(ids)}})
    headless_result("headless bar popouts with the keyboard (Tab reaches every button and row of every popout, Enter and Space press them, Escape closes)", out)


def layouts():
    """The bar layouts and settings the tests load (tests/qml/bar/layouts.json): they name widget
    ids, which the core does not. `baseline` puts every widget that draws text in the bar,
    `baselineSettings` each with its numbers on (the bell's count, the moon's percent, Quick
    Settings' percents); `laptop` is a laptop's layout."""
    return json.loads((TESTS / "qml/bar/layouts.json").read_text())


BAR_SIZES = ("small", "normal", "large")


def run_baseline(reg, size, shot_dir=None):
    """One line for the bar's text (tests/qml/bar/baseline.qml): every built-in widget that
    draws text, in each state that does, on a bar of `size` (Settings → Bar → Size); every text
    stands on one baseline, every icon on one centre. Offscreen; each size is a suite of its own."""
    settings = {"driftBar": {**layouts()["baseline"], "size": size}, **layouts()["baselineSettings"]}
    with bar_files() as tmp, temp_home(settings) as env:
        stand_in_drive(env)
        shot = [f"DRIFT_SHOT={shot_dir}/baseline-{size}"] if shot_dir else []
        code, out = run(["env", "-u", "HYPRLAND_INSTANCE_SIGNATURE", *env, *shot, f"DRIFT_PLUGINS={bar_plugins(reg)}", "QT_QPA_PLATFORM=offscreen", "qs", "-p", str(tmp / "baseline.qml")], 60)
    if shot_dir:
        print(out)
    headless_result(f"headless bar baseline ({size}: every text on one baseline, every icon on one centre)", out)


MUTE_RULE = {"enabled": True, "field": "appName", "pattern": "some-launcher", "matchType": "exact",
             "conditions": [{"field": "summary", "pattern": "Update ready", "matchType": "contains"}],
             "action": "mute", "urgency": "default", "bypassDnd": False}


def run_notifications(reg):
    """drift-notifications (server, popups, NotifHub) and the bar's side of it (NotifLink, the list)
    without windows (tests/qml/notify), in a D-Bus session of its own: it owns
    org.freedesktop.Notifications there, never on the desktop's bus. pw-play, wl-paste and hyprctl
    are stand-ins on PATH; Hyprland is out of reach."""
    if not shutil.which("dbus-run-session"):
        report("FAIL", "headless notifications: dbus-run-session missing (package dbus); never run against the session bus")
        return
    with tempfile.TemporaryDirectory(prefix="drift-notify-") as tmp, temp_home({"driftNotifications": {"timeoutNormalSeconds": 2, "rules": [MUTE_RULE], "cardStyle": "message", "size": "large", "groupApps": False}}) as env:
        for f in (SURFACES / "notifications").iterdir():
            if f.name != "shell.qml":
                os.symlink(f.resolve(), Path(tmp) / f.name)
        os.symlink((SURFACES / "bar/notifications").resolve(), Path(tmp) / "notifications")
        os.symlink((SURFACES / "bar/bar").resolve(), Path(tmp) / "barcard")  # the list's PopoutCard (DRIFT_SHOT)
        shutil.copy(TESTS / "qml/notify/shell.qml", Path(tmp) / "shell.qml")
        shutil.copy(TESTS / "qml/TestRun.qml", Path(tmp) / "TestRun.qml")
        home = Path(env[0].split("=", 1)[1])
        stubs = home / "stubs"
        shutil.copy(TESTS / "qml/notify/hyprctl", stubs / "hyprctl")
        for name in ("pw-play", "wl-paste"):
            shutil.copy(TESTS / "qml/notify/stub", stubs / name)
        state = home / ".local/state/drift/notifications"
        state.mkdir(parents=True)
        now = int(time.time() * 1000)
        (state / "history.json").write_text(json.dumps([
            {"key": "old-1", "time": now - 86400000, "appName": "Mail", "appIcon": "", "summary": "Kept from yesterday", "body": "", "urgency": 1, "image": f"file://{home}/.cache/drift/notifications/old-1.png", "read": True},
            {"key": "old-2", "time": now - 10 * 86400000, "appName": "Mail", "appIcon": "", "summary": "Too old", "body": "", "urgency": 1, "image": "", "read": False}]))
        # Pictures: the kept entry's, the one left out for its age, one no entry names.
        pics = home / ".cache/drift/notifications"
        pics.mkdir(parents=True)
        for name in ("old-1.png", "old-2.png", "1700000000000-7.png"):
            (pics / name).write_bytes(b"png")
        # No service directories: nothing (a portal, plasma's notification waiter) is started on it.
        (Path(tmp) / "bus.conf").write_text(PRIVATE_BUS)
        code, out = run(["dbus-run-session", f"--config-file={tmp}/bus.conf", "--", "env", "-u", "HYPRLAND_INSTANCE_SIGNATURE", *env,
                         f"XDG_STATE_HOME={home}/.local/state", f"XDG_CACHE_HOME={home}/.cache",
                         "qs", "-p", str(Path(tmp) / "shell.qml")], 90, env=WALL_CLOCK_ENV)
    # The app icon that is not there (tests/qml/notify/shell.qml sends it on purpose: an app's path can
    # be gone) is the one "Cannot open" allowed here; the card shows the bell instead.
    headless_result("headless notifications (server on a private bus, rules, do not disturb, fullscreen, replace, history, the bar's list over the socket, a bar restart, group by app, inline reply; no windows)", out,
                    ignore=NO_DAEMON + r"|NotifCard\.qml.*Cannot open: file:///usr/share/icons/nothing\.png")
    run_notif_popups()


def run_notif_popups():
    """The real popups' windows (surfaces/notifications/NotifPopups.qml, tests/qml/notify/popups.qml)
    on a headless sway, the server on a private bus: the other run builds no window, so a
    ReferenceError or a binding loop in this file failed nothing."""
    with tempfile.TemporaryDirectory(prefix="drift-popups-") as tmp, temp_home({}, compositor=True) as env:
        for f in (SURFACES / "notifications").iterdir():
            if f.name != "shell.qml":
                os.symlink(f.resolve(), Path(tmp) / f.name)
        shutil.copy(TESTS / "qml/notify/popups.qml", Path(tmp) / "shell.qml")
        shutil.copy(TESTS / "qml/surfacelayout/layout.js", Path(tmp) / "layout.js")
        home = Path(env[0].split("=", 1)[1])
        shutil.copy(TESTS / "qml/notify/hyprctl-sway", home / "stubs/hyprctl")
        for name in ("pw-play", "wl-paste"):
            shutil.copy(TESTS / "qml/notify/stub", home / "stubs" / name)
        (Path(tmp) / "bus.conf").write_text(PRIVATE_BUS)
        code, out = run(["dbus-run-session", f"--config-file={tmp}/bus.conf", "--", "env", "-u", "HYPRLAND_INSTANCE_SIGNATURE", *env,
                         f"XDG_STATE_HOME={home}/.local/state", f"XDG_CACHE_HOME={home}/.cache", f"DRIFT_FIXTURES={TESTS / 'fixtures/real'}",
                         "qs", "-p", str(Path(tmp) / "shell.qml")], 90, env=WALL_CLOCK_ENV)
    headless_result("headless notification popups (the real windows on a headless sway: a popup maps, room for the shadow)", out)


def run_clipboard(reg):
    """The clipboard picker's state and panel without its windows (tests/qml/clipboard): every file
    of surfaces/clipboard linked in, stand-ins for cliphist, hyprctl, systemctl and systemd-run on
    PATH, so nothing reads the real history or pastes anywhere."""
    if not (SURFACES / "clipboard").is_dir():
        return
    with tempfile.TemporaryDirectory(prefix="drift-clipboard-") as tmp, temp_home({}, compositor=True) as env:
        for f in (SURFACES / "clipboard").iterdir():
            if f.name != "shell.qml":
                os.symlink(f.resolve(), Path(tmp) / f.name)
        shutil.copy(TESTS / "qml/clipboard/shell.qml", Path(tmp) / "shell.qml")
        shutil.copy(TESTS / "qml/TestRun.qml", Path(tmp) / "TestRun.qml")
        shutil.copy(TESTS / "qml/Shot.qml", Path(tmp) / "Shot.qml")
        stubs = Path(env[-1].split("=", 1)[1].split(":", 1)[0])
        shutil.copy(TESTS / "qml/clipboard/cliphist", stubs / "cliphist")
        for name in ("hyprctl", "systemctl", "systemd-run"):
            shutil.copy(TESTS / "qml/clipboard/stub", stubs / name)
        code, out = run(["env", *env, "qs", "-p", str(Path(tmp) / "shell.qml")], 40)
    headless_result("headless clipboard picker (history, filters, paste, delete; no windows)", out)

    def stubs(d):
        shutil.copy(TESTS / "qml/clipboard/cliphist", d / "cliphist")
        for name in ("hyprctl", "systemctl", "systemd-run"):
            shutil.copy(TESTS / "qml/clipboard/stub", d / name)
    run_three_monitors("clipboard", "headless clipboard picker on three monitors (real keys and clicks: open, Escape, toggle, a click on another monitor, Super+V during the exit animation pastes nothing)", stubs)


def run_power(reg):
    """The power menu's state and card without its windows (tests/qml/power). systemctl,
    systemd-run and hyprctl are stand-ins on PATH and Hyprland is out of reach, so nothing can
    suspend, reboot or log out."""
    if not (SURFACES / "power").is_dir():
        return
    with tempfile.TemporaryDirectory(prefix="drift-power-") as tmp, temp_home({}, compositor=True) as env:
        for f in (SURFACES / "power").iterdir():
            if f.name != "shell.qml":
                os.symlink(f.resolve(), Path(tmp) / f.name)
        shutil.copy(TESTS / "qml/power/shell.qml", Path(tmp) / "shell.qml")
        shutil.copy(TESTS / "qml/TestRun.qml", Path(tmp) / "TestRun.qml")
        stubs = Path(env[-1].split("=", 1)[1].split(":", 1)[0])
        for name in ("systemctl", "systemd-run", "hyprctl", "busctl"):
            shutil.copy(TESTS / "qml/power/stub", stubs / name)
        code, out = run(["env", "-u", "HYPRLAND_INSTANCE_SIGNATURE", *env, "DRIFT_LOCKER=drift-test-locker", "qs", "-p", str(Path(tmp) / "shell.qml")], 40)
    headless_result("headless power menu (hold to confirm, keys, actions stubbed; no windows)", out)

    # Quick Settings' power page and the runner of Lock and Suspend.
    with tempfile.TemporaryDirectory(prefix="drift-power-cc-") as tmp, temp_home({}) as env:
        os.symlink(KIT, Path(tmp) / "kit")
        os.symlink(PARTS, Path(tmp) / "parts")
        # The page imports qs.bar like the Wi-Fi page does.
        for f in (SURFACES / "bar").iterdir():
            if f.name not in ("shell.qml", "kit", "parts"):
                os.symlink(f.resolve(), Path(tmp) / f.name)
        shutil.copy(TESTS / "qml/power/quicksettings.qml", Path(tmp) / "quicksettings.qml")
        shutil.copy(TESTS / "qml/TestRun.qml", Path(tmp) / "TestRun.qml")
        stubs = Path(env[-1].split("=", 1)[1].split(":", 1)[0])
        for name in ("systemctl", "loginctl", "hyprctl"):
            shutil.copy(TESTS / "qml/power/stub", stubs / name)
        code, out = run(["env", *env, "DRIFT_LOCKER=drift-test-locker", "qs", "-p", str(Path(tmp) / "quicksettings.qml")], 40)
    headless_result("headless Quick Settings power page (menu shortcut for Reboot, Log out, Power off; refused suspend notifies)", out)

    run_three_monitors("power", "headless power menu on three monitors (real keys and clicks: open, Escape, a click on another monitor, Super+X during the exit animation runs nothing)", power_stubs, ("DRIFT_LOCKER=drift-test-locker",))


def power_stubs(d):
    """The power menu's stand-ins: nothing powers off, it only lands in calls.log."""
    for name in ("systemctl", "systemd-run", "hyprctl", "notify-send"):
        shutil.copy(TESTS / "qml/power/stub", d / name)


def run_polkit(reg):
    """The password dialog's state and card without its windows (tests/qml/polkit): a stand-in flow
    answers for polkitd and PAM, the agent itself is only compiled, so nothing registers with polkit
    and no real password is asked."""
    if not (SURFACES / "polkit").is_dir():
        return
    with tempfile.TemporaryDirectory(prefix="drift-polkit-") as tmp, temp_home({}, compositor=True) as env:
        for f in (SURFACES / "polkit").iterdir():
            if f.name != "shell.qml":
                os.symlink(f.resolve(), Path(tmp) / f.name)
        shutil.copy(TESTS / "qml/polkit/shell.qml", Path(tmp) / "shell.qml")
        shutil.copy(TESTS / "qml/TestRun.qml", Path(tmp) / "TestRun.qml")
        shutil.copy(TESTS / "qml/Shot.qml", Path(tmp) / "Shot.qml")
        code, out = run(["env", "-u", "HYPRLAND_INSTANCE_SIGNATURE", *env, "qs", "-p", str(Path(tmp) / "shell.qml")], 40)
    headless_result("headless password dialog (right and wrong password, cancel, queued requests; no windows, no polkit)", out)
    # Three monitors offscreen, real keys and clicks into each window: never the desktop's.
    run_three_monitors("polkit", "headless password dialog on three monitors (real keys and clicks: type, Authenticate, Cancel, Escape, click outside, an answer in flight, a system that never asks or never confirms a cancel)")


def run_greeter(reg):
    """The login screen (tests/qml/greeter) offscreen against a stand-in greetd on a socket
    (fake_greetd.py): its own passwd, wayland-sessions and state, systemctl a stub; nothing logs in."""
    if not (SURFACES / "greeter").is_dir():
        return
    with tempfile.TemporaryDirectory(prefix="drift-greeter-") as tmp, temp_home({}) as env:
        t = Path(tmp)
        for f in (SURFACES / "greeter").iterdir():
            if f.name != "shell.qml":
                os.symlink(f.resolve(), t / f.name)
        shutil.copy(TESTS / "qml/greeter/shell.qml", t / "shell.qml")
        shutil.copy(TESTS / "qml/TestRun.qml", t / "TestRun.qml")
        shutil.copy(TESTS / "qml/greeter/passwd", t / "passwd")
        for d, name, text in (("local", "hyprland-drift.desktop", (REPO / "session/hyprland-drift.desktop").read_text()),
                              ("usr", "hyprland.desktop", "[Desktop Entry]\nName=Hyprland\nExec=start-hyprland\nType=Application\nDesktopNames=Hyprland\n"),
                              ("usr", "hyprland-drift.desktop", "[Desktop Entry]\nName=Old copy\nExec=old\n")):
            (t / d).mkdir(exist_ok=True)
            (t / d / name).write_text(text)
        (t / "state.json").write_text('{"user": "ben", "session": "hyprland.desktop"}\n')
        sock, log = t / "greetd.sock", t / "greetd.log"
        log.write_text("")
        greetd = subprocess.Popen([sys.executable, str(TESTS / "qml/greeter/fake_greetd.py"), str(sock), str(log)])
        try:
            for _ in range(100):
                if sock.exists():
                    break
                time.sleep(0.05)
            code, out = run(["env", "-u", "HYPRLAND_INSTANCE_SIGNATURE", *env, f"GREETD_SOCK={sock}", f"DRIFT_GREETD_LOG={log}",
                             f"DRIFT_GREETER_PASSWD={t / 'passwd'}", f"DRIFT_GREETER_SESSIONS={t / 'local'} {t / 'usr'}",
                             f"DRIFT_GREETER_STATE={t / 'state.json'}", f"DRIFT_GREETER_ICONS={t / 'icons'}", "DRIFT_GREETER_STAY=1",
                             "qs", "-p", str(t / "shell.qml")], 40)
        finally:
            greetd.kill()
            greetd.wait()
    # Quickshell cancels after a failed login and logs greetd's answer to that as unexpected (0.3.2).
    headless_result("headless login screen (people, sessions, a wrong password, a second question, the session started and remembered, power on the second press; a stand-in greetd)", out,
                    ignore=f"(?:{NO_DAEMON})|Received unexpected greetd response .*success")


# A surface file's own layer windows, renamed for StandInPanel (tests/qml/StandInPanel.qml), and
# their layer-shell settings, which only a layer window takes (a plain one fails to be created): the
# keyboard focus goes to StandInPanel's `keyboard`, the rest out.
PANEL_WINDOW = re.compile(r"^(\s*)PanelWindow(\s*\{)", re.M)
LAYER_KEYBOARD = re.compile(r"^(\s*)WlrLayershell\.keyboardFocus(\s*:)", re.M)
LAYER_SETTING = re.compile(r"^\s*WlrLayershell\.\w+\s*:.*\n", re.M)


def stand_in_text(text):
    return LAYER_SETTING.sub("", LAYER_KEYBOARD.sub(r"\1keyboard\2", PANEL_WINDOW.sub(r"\1StandInPanel\2", text)))


# kit/qs/Overlay.qml for the headless window tests: a layer surface has no offscreen
# backend, so the real file with only its window type replaced. Its rules stay its own: where it
# maps (`visible:`), the click outside, Appear that calls finish(), KeepAlive, the scrim.
# Replaced: PanelWindow by a FloatingWindow of the screen's size, the layer settings and the
# window's anchors gone, and what Hyprland does for an Exclusive layer (the keyboard on the
# panel's monitor) done by the window itself.
OVERLAY_WINDOW = """
    // Stand-in only (bin/drift_lib/testing.py, overlay_stand_in): a plain window per screen.
    implicitWidth: 1280
    implicitHeight: 800
    readonly property var qw: contentItem.Window.window
    // For the tests: the panel's box, to find where it is shown.
    readonly property alias box: box
    function grab() {
        if (active)
            qw.requestActivate();
    }
    onActiveChanged: grab()
    Connections {
        target: win.owner
        function onShownChanged() {
            Qt.callLater(win.grab);
        }
    }
"""
WINDOW_ANCHORS = re.compile(r"^    anchors \{\n(?:        \w+: true\n)+    \}\n", re.M)


def overlay_stand_in(text=None):
    """kit/qs/Overlay.qml (or `text`) as StandInOverlay.qml beside a test shell. Fails loudly when
    the real file no longer has what is replaced: a stand-in that silently kept the old shape
    would test something else."""
    text = (KIT / "qs/Overlay.qml").read_text() if text is None else text
    out, n = re.subn(r"^PanelWindow \{\n    id: win\n", "FloatingWindow {\n    id: win\n" + OVERLAY_WINDOW, text, count=1, flags=re.M)
    out, a = WINDOW_ANCHORS.subn("", out, count=1)
    if n != 1 or a != 1:
        raise RuntimeError("kit/qs/Overlay.qml: no `PanelWindow {\\n    id: win` or no window anchors block; update overlay_stand_in")
    out = LAYER_SETTING.sub("", re.sub(r"^\s*exclusionMode:.*\n", "", out, flags=re.M))
    return out.replace('import "../motion"\n', 'import "kit/motion"\nimport "kit/qs"\n', 1).replace("import Quickshell.Wayland\n", "", 1)


@contextmanager
def fake_hypr(data):
    """A stand-in Hyprland (tests/qml/fake_hypr.py) answering from `data` ({"monitors": […],
    "clients": […], …}) while the block runs: env arguments that point Quickshell's Hyprland module
    and HyprQuery at it, and DRIFT_TEST_HYPR, its folder (data.json to change the answers,
    requests.log with every request and dispatch)."""
    # A unix socket path must stay under 108 bytes: a short folder in /tmp.
    with tempfile.TemporaryDirectory(prefix="dh-", dir="/tmp" if os.path.isdir("/tmp") else None) as run_dir:
        folder = Path(run_dir) / "hypr/sig"
        folder.mkdir(parents=True)
        (folder / "data.json").write_text(json.dumps(data))
        (folder / "requests.log").write_text("")
        fake = subprocess.Popen([sys.executable, "-I", str(TESTS / "qml/fake_hypr.py"), str(folder), str(folder / "data.json")],
                                stdout=subprocess.PIPE, text=True)
        try:
            if fake.stdout.readline().strip() != "READY":
                raise RuntimeError("fake_hypr.py did not start")
            yield [f"XDG_RUNTIME_DIR={run_dir}", "HYPRLAND_INSTANCE_SIGNATURE=sig", f"DRIFT_HYPR_SOCKET={folder / '.socket.sock'}",
                   f"DRIFT_TEST_HYPR={folder}"]
        finally:
            fake.terminate()
            fake.wait(5)


def run_three_monitors(surface, label, stubs=None, extra_env=(), stand_in=(), hypr=None, ignore=None, test=None, files=(), settings=None):
    """tests/qml/<surface>/windows.qml offscreen on three screens named like a laptop's
    (DP-4, DP-9, DP-6), with real keys and clicks into each window: surfaces/<surface> and
    tests/qml/StandInOverlay.qml (kit's Overlay as plain windows) linked in next to it. `stubs`
    copies the suite's stand-ins into the stub folder on PATH. `stand_in`: surface files that are
    copied with their PanelWindows as tests/qml/StandInPanel.qml (a surface with windows of its own,
    not kit's Overlay), and kit files named there (a kit file with windows of its own) the same way, used by
    those copies as StandIn<Name>. `hypr`: what a stand-in Hyprland answers (fake_hypr). `test`: another
    test file than windows.qml (a surfacelayout run), `files`: more files copied next to it,
    `settings`: the run's settings.json (default: none set)."""
    screens = {"screens": [{"name": n, "x": i * 2560, "y": 0, "width": 2560, "height": 1440, "logicalDpi": 96, "logicalBaseDpi": 96, "dpr": 1}
                           for i, n in enumerate(("DP-4", "DP-9", "DP-6"))]}
    with tempfile.TemporaryDirectory(prefix=f"drift-{surface}-") as tmp, temp_home(settings or {}) as env, \
            (fake_hypr(hypr) if hypr is not None else nullcontext([])) as hypr_env:
        # A kit file with windows of its own becomes StandIn<Name>.qml here,
        # and the surface's stand-in copies use that name.
        kit_types = {Path(k).stem: f"StandIn{Path(k).stem}" for k in stand_in if k.startswith("kit/")}
        for k in stand_in:
            if k.startswith("kit/"):
                text = stand_in_text((REPO / k).read_text())
                (Path(tmp) / f"{kit_types[Path(k).stem]}.qml").write_text(text.replace("import QtQuick\n", 'import QtQuick\nimport "kit/qs"\n', 1))
        for f in (SURFACES / surface).iterdir():
            if f.name == "shell.qml":
                continue
            if f.name in stand_in:
                text = stand_in_text(f.read_text())
                for name, standin in kit_types.items():
                    text = re.sub(rf"^(\s*){name}(\s*\{{)", rf"\1{standin}\2", text, flags=re.M)
                (Path(tmp) / f.name).write_text(text)
            else:
                os.symlink(f.resolve(), Path(tmp) / f.name)
        shutil.copy(test or TESTS / f"qml/{surface}/windows.qml", Path(tmp) / "shell.qml")
        for f in files:
            shutil.copy(f, Path(tmp) / f.name)
        (Path(tmp) / "StandInOverlay.qml").write_text(overlay_stand_in())
        for name in ("StandInPanel.qml", "standins.js", "TestRun.qml"):
            shutil.copy(TESTS / f"qml/{name}", Path(tmp) / name)
        (Path(tmp) / "screens.json").write_text(json.dumps(screens))
        if stubs:
            stubs(Path(env[-1].split("=", 1)[1].split(":", 1)[0]))
        code, out = run(["env", "-u", "WAYLAND_DISPLAY", "-u", "DISPLAY", "-u", "HYPRLAND_INSTANCE_SIGNATURE", *env, *hypr_env, *extra_env,
                         f"QT_QPA_PLATFORM=offscreen:configfile={Path(tmp) / 'screens.json'}", "qs", "-p", str(Path(tmp) / "shell.qml")], 60)
    headless_result(label, out, ignore=ignore)


# Hyprland as the switcher sees it on three monitors (DP-4, DP-9, DP-6): the pointer on DP-9, four
# windows there in focus order (two on its other workspace), one on DP-4.
SWITCHER_HYPR = {
    "monitors": [{"id": i, "name": n, "description": f"Test {n}", "x": i * 2560, "y": 0, "width": 2560, "height": 1440, "scale": 1,
                  "focused": n == "DP-9", "activeWorkspace": {"id": i * 10 + 1, "name": str(i * 10 + 1)}}
                 for i, n in enumerate(("DP-4", "DP-9", "DP-6"))],
    "workspaces": [{"id": 1, "name": "1", "monitor": "DP-4", "monitorID": 0, "windows": 1},
                   {"id": 11, "name": "11", "monitor": "DP-9", "monitorID": 1, "windows": 2},
                   {"id": 12, "name": "12", "monitor": "DP-9", "monitorID": 1, "windows": 2},
                   {"id": 21, "name": "21", "monitor": "DP-6", "monitorID": 2, "windows": 0}],
    "clients": [{"address": f"0x{a}", "mapped": True, "hidden": False, "monitor": m, "workspace": {"id": w, "name": str(w)},
                 "class": c, "title": t, "pid": 0, "size": [1200, 800], "at": [0, 0], "focusHistoryID": h}
                for a, m, w, c, t, h in (("a1", 1, 11, "editor", "Editor", 0), ("a2", 1, 11, "browser", "Browser", 1),
                                         ("a3", 0, 1, "chat", "Chat", 2), ("a4", 1, 12, "terminal", "Terminal", 3),
                                         ("a5", 1, 12, "files", "Files", 4))],
    "cursorpos": {"x": 3000, "y": 500},
    "activeworkspace": {"id": 11, "name": "11", "monitor": "DP-9"},
}


# The launcher's Hyprland: the same three monitors, a window on every active workspace (no Landing).
LAUNCHER_HYPR = {**SWITCHER_HYPR, "clients": SWITCHER_HYPR["clients"] + [
    {"address": "0xa7", "mapped": True, "hidden": False, "monitor": 2, "workspace": {"id": 21, "name": "21"}, "class": "music",
     "title": "Music", "pid": 0, "size": [1200, 800], "at": [0, 0], "focusHistoryID": 6}]}


def launcher_stubs(folder):
    """The launcher's stand-ins: a systemd-run that only logs, two test apps (Alpha with its own
    action) and the real-shaped apps of tests/fixtures/real/apps.json."""
    (folder / "systemd-run").write_text('#!/bin/sh\necho "systemd-run $*" >>"$HOME/calls.log"\n'
                                       'case "$1" in --version) echo "systemd 255 (255)" ;; esac\n')
    (folder / "systemd-run").chmod(0o755)
    apps = folder.parent / ".local/share/applications"
    apps.mkdir(parents=True, exist_ok=True)
    for name in ("Alpha", "Beta"):
        (apps / f"drift-test-{name.lower()}.desktop").write_text(
            f"[Desktop Entry]\nType=Application\nName=Drift Test {name}\nExec=drift-test-app {name.lower()}\nIcon=application-x-executable\n"
            + ("Actions=private;\n\n[Desktop Action private]\nName=New Private Window\nExec=drift-test-app alpha --private\n" if name == "Alpha" else ""))
    # And the real-shaped apps (tests/fixtures/real/apps.json): a 60-character name, no icon, a missing one.
    for i, app in enumerate(json.loads((TESTS / "fixtures/real/apps.json").read_text())):
        (apps / f"drift-real-{i}.desktop").write_text(
            f"[Desktop Entry]\nType=Application\nName={app['name']}\nExec={app['exec']}\n" + (f"Icon={app['icon']}\n" if app["icon"] else ""))


def run_launcher(reg):
    """The launcher on three monitors (tests/qml/launcher/windows.qml) against a stand-in Hyprland,
    with two test apps and a systemd-run that only logs: it opens on the pointer's monitor, typing
    finds the apps, keys move the selection, Enter starts one, Escape, a toggle and a click on
    another monitor start nothing."""
    if not (SURFACES / "launcher").is_dir():
        return

    run_three_monitors("launcher", "headless launcher on three monitors (real keys and clicks: open on the pointer's monitor, typing, "
                       "Down, Up, Tab and Shift+Tab, Enter starts the app on an empty workspace, an app's own action by its name and with Right, Escape, a toggle and a click on "
                       "another monitor start nothing, a settings page runs $DRIFT_BIN)", launcher_stubs, extra_env=("DRIFT_BIN=drift-test-bin",),
                       stand_in=("LauncherWindow.qml",), hypr=LAUNCHER_HYPR,
                       ignore=NO_DAEMON + r"|quickshell\.wayland\.buffer\.dmabuf.*No GL context")


def run_dock_menu(reg):
    """The dock's right-click menu (tests/qml/dockmenu) with a stand-in dock, a test app with its
    own action and a systemd-run that only logs: the rows and their order, an action started."""
    if not (SURFACES / "dock").is_dir():
        return
    strays = stand_in_strays(TESTS / "qml/dockmenu/Host.qml", SURFACES / "dock/Dock.qml")
    if strays:
        report("FAIL", f"headless dock menu: tests/qml/dockmenu/Host.qml has {', '.join(strays)}, which surfaces/dock/Dock.qml "
                       "does not (renamed or gone there? the stand-in follows the dock; its own helpers go on its `// Stand-in only:` line)")
    with tempfile.TemporaryDirectory(prefix="drift-dockmenu-") as tmp, temp_home({}) as env:
        for f in (SURFACES / "dock").iterdir():
            if f.name != "shell.qml":
                os.symlink(f.resolve(), Path(tmp) / f.name)
        shutil.copy(TESTS / "qml/dockmenu/shell.qml", Path(tmp) / "shell.qml")
        shutil.copy(TESTS / "qml/dockmenu/Host.qml", Path(tmp) / "Host.qml")
        shutil.copy(TESTS / "qml/TestRun.qml", Path(tmp) / "TestRun.qml")
        stubs = Path(env[-1].split("=", 1)[1].split(":", 1)[0])
        (stubs / "systemd-run").write_text('#!/bin/sh\necho "systemd-run $*" >>"$HOME/calls.log"\n'
                                          'case "$1" in --version) echo "systemd 255 (255)" ;; esac\n')
        (stubs / "systemd-run").chmod(0o755)
        apps = stubs.parent / ".local/share/applications"
        apps.mkdir(parents=True, exist_ok=True)
        (apps / "drift-test-alpha.desktop").write_text(
            "[Desktop Entry]\nType=Application\nName=Drift Test Alpha\nExec=drift-test-app alpha\nIcon=application-x-executable\n"
            "Actions=private;\n\n[Desktop Action private]\nName=New Private Window\nExec=drift-test-app alpha --private\n")
        # An app with its own new-window action: Drift's own "New window" row stays away.
        (apps / "drift-test-beta.desktop").write_text(
            "[Desktop Entry]\nType=Application\nName=Drift Test Beta\nExec=drift-test-app beta\nIcon=application-x-executable\n"
            "Actions=new-window;\n\n[Desktop Action new-window]\nName=New Window\nExec=drift-test-app beta --new-window\n")
        code, out = run(["env", "-u", "HYPRLAND_INSTANCE_SIGNATURE", *env, "qs", "-p", str(Path(tmp) / "shell.qml")], 40)
    headless_result("headless dock menu (an app's own actions above New window, an action started, no second New window)", out)


# The Hyprland of the events suite: three monitors (DP-4, DP-6, DP-5), the
# middle one on workspace 30, which Quickshell is not told about (not in j/workspaces), a video player
# on the right one. The suite adds a browser on 30 itself (data.json, then events).
EVENTS_HYPR = {
    "status": {"configProvider": "lua"},
    "monitors": [{"id": i, "name": n, "description": f"Test {n}", "x": i * 2560, "y": 0, "width": 2560, "height": 1440, "scale": 1,
                  "focused": n == "DP-5", "activeWorkspace": {"id": int(w), "name": w}, "specialWorkspace": {"id": 0, "name": ""}}
                 for i, (n, w) in enumerate((("DP-4", "11"), ("DP-6", "30"), ("DP-5", "51")))],
    "workspaces": [{"id": 11, "name": "11", "monitor": "DP-4", "monitorID": 0, "windows": 0},
                   {"id": 51, "name": "51", "monitor": "DP-5", "monitorID": 2, "windows": 1}],
    "clients": [{"address": "0x77", "mapped": True, "hidden": False, "monitor": 2, "workspace": {"id": 51, "name": "51"}, "class": "mpv",
                 "title": "Holiday video", "pid": 1, "size": [1200, 800], "at": [0, 0], "focusHistoryID": 0, "tags": []}],
    "activeworkspace": {"id": 51, "name": "51", "monitor": "DP-5"},
}


def run_hypr_events(reg):
    """Bar widgets in real Quickshell on three monitors against a stand-in Hyprland that sends events
    (tests/qml/hyprevents/shell.qml): Quickshell's Hyprland objects as they really go wrong (a
    window that opens on a workspace Quickshell has not tracked), and what the widgets show then."""
    screens = {"screens": [{"name": n, "x": i * 2560, "y": 0, "width": 2560, "height": 1440, "logicalDpi": 96, "logicalBaseDpi": 96, "dpr": 1}
                           for i, n in enumerate(("DP-4", "DP-6", "DP-5"))]}
    with tempfile.TemporaryDirectory(prefix="drift-hyprevents-") as tmp, temp_home({}) as env, fake_hypr(EVENTS_HYPR) as hypr_env:
        shutil.copy(TESTS / "qml/hyprevents/shell.qml", Path(tmp) / "shell.qml")
        shutil.copy(TESTS / "qml/TestRun.qml", Path(tmp) / "TestRun.qml")
        os.symlink(KIT, Path(tmp) / "kit")
        os.symlink(PARTS, Path(tmp) / "parts")
        (Path(tmp) / "screens.json").write_text(json.dumps(screens))
        code, out = run(["env", "-u", "WAYLAND_DISPLAY", "-u", "DISPLAY", "-u", "HYPRLAND_INSTANCE_SIGNATURE", *env, *hypr_env,
                         f"QT_QPA_PLATFORM=offscreen:configfile={Path(tmp) / 'screens.json'}", "qs", "-p", str(Path(tmp) / "shell.qml")], 40)
    headless_result("headless Hyprland events on three monitors (the window title of a window on a workspace Quickshell has not tracked)", out,
                    ignore=NO_DAEMON + r"|not previously tracked|hyprland-toplevel-mapping")


def run_switcher(reg):
    """The window switcher on three monitors (tests/qml/switcher/windows.qml) against a stand-in
    Hyprland: it opens on the pointer's monitor, keys move the pick, Enter focuses it, Escape and a
    click outside switch nothing."""
    if not (SURFACES / "switcher").is_dir():
        return
    run_three_monitors("switcher", "headless window switcher on three monitors (real keys and clicks: open on the pointer's monitor, "
                       "Tab, Shift+Tab and arrows, Enter focuses the pick, a resting pointer picks nothing, Escape, a click outside and one on another monitor switch nothing, a quick tap, 30 windows fit, more scroll)",
                       extra_env=(f"DRIFT_FIXTURES={TESTS / 'fixtures/real'}",), stand_in=("Switcher.qml",), hypr=SWITCHER_HYPR,
                       # The live previews (ScreencopyView) have no GL offscreen; they show the app icon.
                       ignore=NO_DAEMON + r"|quickshell\.wayland\.buffer\.dmabuf.*No GL context")


def run_overview(reg):
    """The workspace overview on three monitors (tests/qml/overview/windows.qml) against a
    stand-in Hyprland: Super+Tab opens it on that monitor, the keys and the pointer move the one
    pick, Enter goes there, Escape, a click outside and a second Super+Tab go nowhere."""
    if not (SURFACES / "overview").is_dir():
        return
    run_three_monitors("overview", "headless workspace overview on three monitors (real keys and pointer: open, each monitor its workspaces, "
                       "one picked card, Up/Down/Home/End, the pointer picks once it moved, Enter, Escape, a click outside, the toggle; "
                       "Delete, Shift+Down, a drag onto another card, a middle click)",
                       stand_in=("Overview.qml",), hypr=SWITCHER_HYPR,
                       # The live previews (ScreencopyView) have no GL offscreen.
                       ignore=NO_DAEMON + r"|quickshell\.wayland\.buffer\.dmabuf.*No GL context")


# The dock's Hyprland: DP-9's two windows leave the dock free, DP-4's one covers it, DP-6
# has none.
DOCK_HYPR = {**SWITCHER_HYPR, "clients": [
    {"address": f"0x{a}", "mapped": True, "hidden": False, "monitor": m, "workspace": {"id": w, "name": str(w)}, "class": c, "title": c,
     "pid": 0, "at": at, "size": size, "focusHistoryID": h, "fullscreen": 0, "floating": True}
    for a, m, w, c, at, size, h in (("d1", 1, 11, "dt-editor", [2660, 100], [1200, 800], 0), ("d2", 1, 11, "dt-browser", [3900, 100], [1000, 800], 1),
                                    ("d3", 0, 1, "dt-chat", [0, 0], [2560, 1440], 2))]}


def run_dock(reg):
    """The dock on three monitors (tests/qml/dock/windows.qml) against a stand-in Hyprland
    that sends events: each monitor's windows, the hide modes, an icon that joins and leaves."""
    if not (SURFACES / "dock").is_dir():
        return
    run_three_monitors("dock", "headless dock on three monitors (each monitor its windows' apps, smart, always and never, "
                       "a window that opens and one that closes, a pinned app)",
                       stand_in=("Dock.qml",), hypr=DOCK_HYPR, ignore=NO_DAEMON + r"|not previously tracked|hyprland-toplevel-mapping")


def run_osd(reg):
    """The OSD's card in every state and size without its window (tests/qml/osd)."""
    if not (SURFACES / "osd").is_dir():
        return
    with tempfile.TemporaryDirectory(prefix="drift-osd-") as tmp, temp_home({}, compositor=True) as env:
        for f in (SURFACES / "osd").iterdir():
            if f.name != "shell.qml":
                os.symlink(f.resolve(), Path(tmp) / f.name)
        shutil.copy(TESTS / "qml/osd/shell.qml", Path(tmp) / "shell.qml")
        shutil.copy(TESTS / "qml/TestRun.qml", Path(tmp) / "TestRun.qml")
        # An app with an icon, for the app volume state.
        apps = Path(next(a for a in env if a.startswith("HOME=")).partition("=")[2]) / ".local/share/applications"
        apps.mkdir(parents=True, exist_ok=True)
        (Path(tmp) / "app.png").write_bytes(PNG_1PX)
        (apps / "drift-test-app.desktop").write_text(
            f"[Desktop Entry]\nType=Application\nName=Drift Test\nExec=true\nIcon={tmp}/app.png\n")
        code, out = run(["env", *env, "qs", "-p", str(Path(tmp) / "shell.qml")], 40)
    headless_result("headless OSD (every state and size centred; no windows)", out)
    run_osd_brightness()


def run_osd_brightness():
    """The OSD's brightness key without a backlight (tests/qml/osd/brightness.qml): a folder stands in
    for /sys/class, brightnessctl and ddcutil are stubs that log. The service runs only from the key
    until the popup is gone, and reads the value from the file, never from a process; the
    keyboard light steps by level; a monitor plugged in and a re-dock are found again."""
    with tempfile.TemporaryDirectory(prefix="drift-osd-") as tmp, temp_home({}) as env:
        home = Path(next(a for a in env if a.startswith("HOME=")).partition("=")[2])
        stubs = home / "stubs"
        (home / "sys/backlight/fake").mkdir(parents=True)
        (home / "sys/backlight/fake/actual_brightness").write_text("400\n")
        (home / "sys/backlight/fake/max_brightness").write_text("1000\n")
        (home / "sys/leds/fake::kbd_backlight").mkdir(parents=True)
        (home / "sys/leds/fake::kbd_backlight/brightness").write_text("1\n")
        # ddcutil lists what the test writes to ~/ddc-detect (a monitor plugged in, a re-dock).
        for name, text in {"brightnessctl": 'echo "brightnessctl $*" >>"$HOME/calls.log"\n'
                                            'case "$*" in "-m -l") printf "fake,backlight,400,40%%,1000\\nfake::kbd_backlight,leds,1,50%%,2\\n" ;; esac',
                           "ddcutil": 'echo "ddcutil $*" >>"$HOME/calls.log"\n'
                                      'case "$*" in detect*) cat "$HOME/ddc-detect" 2>/dev/null ;; *getvcp*) echo "VCP 10 C 50 100" ;; esac'}.items():
            (stubs / name).write_text(f"#!/bin/sh\n{text}\n")
            (stubs / name).chmod(0o755)
        for f in (SURFACES / "osd").iterdir():
            if f.name != "shell.qml":
                os.symlink(f.resolve(), Path(tmp) / f.name)
        shutil.copy(TESTS / "qml/osd/brightness.qml", Path(tmp) / "shell.qml")
        shutil.copy(TESTS / "qml/TestRun.qml", Path(tmp) / "TestRun.qml")
        code, out = run(["env", *env, "qs", "-p", str(Path(tmp) / "shell.qml")], 60)
    headless_result("headless OSD brightness keys (held until the popup is gone, value read from a file, no polling process, monitors found again)", out)


# The smallest PNG there is (1x1, grey): pictures for the wallpaper page.
# The sandbox's bin/drift after `red` (update_sandbox): Python, as the full test of `drift update
# --test` runs it; its `test` fails while RED is in the commit.
SANDBOX_DRIFT = """#!/usr/bin/env python3
import os, sys
with open(os.path.expanduser("~/calls.log"), "a") as f:
    f.write("drift-sandbox " + " ".join(sys.argv[1:]) + "\\n")
if sys.argv[1:2] == ["test"] and os.path.exists("RED"):
    print("FAIL  unit: red")
    print("run again while fixing: drift test unit")
    sys.exit(1)
"""
PNG_1PX = bytes.fromhex("89504e470d0a1a0a0000000d49484452000000010000000108000000003a7e9b55"
                        "0000000a49444154789c636800000082008177cd72b60000000049454e44ae426082")


def update_sandbox(root):
    """Settings → Updates's checkout: a clone one pull request behind its origin (a new launcher file,
    merged as GitHub merges, with a step by hand); its bin/drift logs what the update asks of it to
    ~/calls.log. Two branches in `up` the test pushes to main later: `red`, whose full test
    fails, and `green` after it, whose test passes."""
    env = git_env(GIT_AUTHOR_NAME="t", GIT_AUTHOR_EMAIL="t@t", GIT_COMMITTER_NAME="t", GIT_COMMITTER_EMAIL="t@t")

    def git(cwd, *args):
        subprocess.run(["git", "-c", "core.hooksPath=/dev/null", "-c", "commit.gpgsign=false", "-c", "init.defaultBranch=main", *args],
                       cwd=cwd, env=env, check=True, capture_output=True)

    def put(path, text):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)
    up = root / "up"
    git(root, "init", "-q", "--bare", "origin.git")
    git(root, "clone", "-q", "origin.git", "up")
    put(up / "bin/drift", '#!/bin/sh\necho "drift-sandbox $*" >>"$HOME/calls.log"\n')
    (up / "bin/drift").chmod(0o755)
    put(up / "deps.json", '{"deps": [], "sources": {}}')
    put(up / "parts/style/part.json", json.dumps({"kind": "core"}))
    put(up / "parts/launcher/part.json", json.dumps({"kind": "surface", "qs": "launcher", "service": "drift-launcher"}))
    git(up, "add", "-A")
    git(up, "commit", "-q", "-m", "start")
    git(up, "push", "-q", "origin", "main")
    git(root, "clone", "-q", "origin.git", "here")
    git(up, "checkout", "-q", "-b", "issue/7-search")
    put(up / "surfaces/launcher/Search.qml", "import QtQuick\nItem {}\n")
    git(up, "add", "-A")
    git(up, "commit", "-q", "-m", "launcher: search")
    git(up, "checkout", "-q", "main")
    git(up, "merge", "-q", "--no-ff", "issue/7-search", "-m", "Merge pull request #7 from x/issue/7-search",
        "-m", "Launcher search\n\nAfter the merge: log out and in once")
    git(up, "push", "-q", "origin", "main")
    git(up, "checkout", "-q", "-b", "red")
    put(up / "bin/drift", SANDBOX_DRIFT)
    put(up / "RED", "")
    git(up, "add", "-A")
    git(up, "commit", "-q", "-m", "launcher: red")
    git(up, "checkout", "-q", "-b", "green")
    git(up, "rm", "-q", "RED")
    git(up, "commit", "-q", "-m", "launcher: green")
    git(up, "checkout", "-q", "main")
    return root / "here"


@contextmanager
def settings_app():
    """(folder, env, home, drift): the settings app's files in a folder of their own, a home with
    something for every page in it, and the `drift` it calls."""
    with tempfile.TemporaryDirectory(prefix="drift-settings-") as tmp:
        for f in (SURFACES / "settings").iterdir():
            if f.name != "shell.qml":
                os.symlink(f.resolve(), Path(tmp) / f.name)
        with temp_home({"driftTime": {"enabled": True}, "driftInput": {"kbLayout": ["de"]}, "driftNotifications": {"rules": [MUTE_RULE]}}) as env:
            # Drift's session.json with a wallpaper in a folder of two pictures and a hidden tray icon.
            home = Path(env[0].split("=", 1)[1])
            pics = home / "Pictures"
            pics.mkdir()
            for name in ("a.png", "b.png"):
                (pics / name).write_bytes(PNG_1PX)
            state = home / ".local/state/drift"
            state.mkdir(parents=True)
            (state / "session.json").write_text(json.dumps({"configVersion": 7, "wallpaperPath": str(pics / "b.png"), "hiddenTrayIds": ["gone-app"]}))
            # Displays and Autostart: monitors and units from stand-ins, the real drift-autostart on
            # a list and a custom.lua in the temp home. Nothing is started.
            stubs = home / "stubs"
            shutil.copy(TESTS / "qml/settingsapp/hyprctl", stubs / "hyprctl")
            shutil.copy(TESTS / "qml/settingsapp/systemctl", stubs / "systemctl")
            shutil.copy(TESTS / "qml/settingsapp/systemd-run", stubs / "systemd-run")
            # A red full test (Settings → Updates's "Test and update") notifies: never on the desktop.
            (stubs / "notify-send").write_text('#!/bin/sh\necho "notify-send $*" >>"$HOME/calls.log"\n')
            for stub in ("hyprctl", "systemctl", "systemd-run", "notify-send"):
                (stubs / stub).chmod(0o755)
            # Calendar's feeds: the real drift-calendar writes the temp home's calendar-url.
            (home / ".local/bin").mkdir(parents=True, exist_ok=True)
            (home / ".local/bin/drift-calendar").symlink_to(PARTS / "calendar/drift-calendar")
            (home / ".config/hypr").mkdir()
            (home / ".config/hypr/custom.lua").write_text('require("monitors")\n-- autostart: Tray bridge | Wine tray icons\nhl.exec_cmd("/x/drift-autostart run")\n')
            (home / ".config/drift/autostart").write_text("# kept\non | Chat | network, tray | letschat\noff | Lights | delay 5 | openrgb\n")
            # Installed apps' autostart entries: only the temp home's system folder, two stand-in apps.
            (home / "xdg/autostart").mkdir(parents=True)
            for exe, name in (("zzdrift-tray", "Zzdrift Tray"), ("blueman-applet", "Blueman Applet")):
                (home / f"xdg/autostart/{exe}.desktop").write_text(f"[Desktop Entry]\nType=Application\nName={name}\nExec={exe}\n")
                (stubs / exe).write_text("#!/bin/sh\n")
                (stubs / exe).chmod(0o755)
            units = home / ".config/systemd/user"
            units.mkdir(parents=True)
            (units / "drift-dock.service").write_text("[Unit]\nDescription=Dock\n[Install]\nWantedBy=graphical-session.target\n")
            (units / "backup.service").write_text("[Unit]\nDescription=Backup\n[Install]\nWantedBy=default.target\n")
            apps = home / ".local/share/applications"
            apps.mkdir(parents=True, exist_ok=True)
            (apps / "zzdrifttest.desktop").write_text("[Desktop Entry]\nType=Application\nName=Zzdrift Test\nExec=true\n")
            (apps / "qqdriftedit.desktop").write_text("[Desktop Entry]\nType=Application\nName=Qqdrift Edit\nExec=true\nMimeType=text/plain;\n")
            # Two cursor themes for Keyboard & Mouse: one with a readable arrow, one whose file is junk.
            import struct
            pixels = struct.pack("<I", 0xFF3060C0) * 16
            for theme, data in (("ZzDriftCursor", b"Xcur" + struct.pack("<3I", 16, 0x10000, 1) + struct.pack("<3I", 0xFFFD0002, 32, 28)
                                 + struct.pack("<9I", 36, 0xFFFD0002, 32, 1, 4, 4, 0, 0, 0) + pixels), ("ZzNoPicture", b"junk")):
                (home / f".icons/{theme}/cursors").mkdir(parents=True)
                (home / f".icons/{theme}/cursors/left_ptr").write_bytes(data)
            # A drop-in widget from the template (one that folds: the Display card), a folder that is
            # none yet and one named like the bar's own tray.
            agenda = home / ".config/drift/widgets/agenda"
            shutil.copytree(TEMPLATES / "drop-in", agenda)
            manifest = json.loads((agenda / "widget.json").read_text())
            (agenda / "widget.json").write_text(json.dumps(dict(manifest, display=True)))
            (home / ".config/drift/widgets/broken").mkdir()
            shutil.copytree(TEMPLATES / "drop-in", home / ".config/drift/widgets/tray")
            # Settings → Updates: `drift update` works on a sandbox checkout, the rest on this repo;
            # the last doctor's verdict is kept.
            (home / "sandbox").mkdir()
            here = update_sandbox(home / "sandbox")
            drift_bin = home / "drift-wrapper"
            # `drift apply` fails while $HOME/apply-fails holds a line of text (the page shows it):
            # its line goes where a real apply puts what it said, and the next apply runs in full.
            fails = '{ a="$HOME/.local/state/drift/apply"; mkdir -p "$a"; rm -f "$a/applied.json"; printf \'{"at": %s, "problems": {"*": "%s"}}\\n\' "$(date +%s%N)" "$(head -1 "$HOME/apply-fails")" > "$a/problems.json"; exit 1; }'
            drift_bin.write_text(f'#!/bin/sh\n[ "$1" = update ] && export DRIFT_REPO="{here}"\n'
                                 f'[ "$1" = apply ] && grep -q . "$HOME/apply-fails" 2>/dev/null && {fails}\n'
                                 f'exec "{TESTS.parent / "bin/drift"}" "$@"\n')
            drift_bin.chmod(0o755)
            (state / "doctor.json").write_text(json.dumps({"time": int(time.time()), "fails": 1, "warns": 1, "problems": [
                {"level": "FAIL", "text": "the bar is gone"}, {"level": "WARN", "text": "look at this"}]}))
            yield Path(tmp), env, home, drift_bin


def run_settings_app(reg):
    """drift · Settings without its window (tests/qml/settingsapp): every file of
    surfaces/settings linked in next to the test, every page loaded, writes."""
    pages = sum(bool(p.get("store")) for p in all_parts(reg))
    with settings_app() as (tmp, env, home, drift_bin):
        shutil.copy(TESTS / "qml/settingsapp/shell.qml", tmp / "shell.qml")
        pics = home / "Pictures"
        code, out = run(["env", *env, f"DRIFT_PAGES={pages}", f"DRIFT_HOME={home}", f"DRIFT_BIN={drift_bin}", f"DRIFT_PICS={pics}",
                         f"DRIFT_AUTOSTART={TESTS.parent / 'parts/autostart/drift-autostart'}", f"XDG_CONFIG_DIRS={home / 'xdg'}",
                         "XDG_CURRENT_DESKTOP=Hyprland",
                         f"DRIFT_DEFAULT_APPS={TESTS.parent / 'parts/defaultApps/drift-default-apps'}",
                         f"DRIFT_DISPLAYS={TESTS.parent / 'bin/drift-displays'}", f"DRIFT_DISPLAYS_STATE={home / 'displays'}", "qs", "-p", str(tmp / "shell.qml")], 90)
        headless_result("headless settings app (every page, writes)", out, errors=HEADLESS_ERRORS + r"|Cannot assign")


def run_settings_keys(reg):
    """The same home in a window with real key events: Wallpaper, Night Light and Displays with the
    keyboard only; then the welcome page of a home with no settings.json."""
    with settings_app() as (tmp, env, home, drift_bin):
        shutil.copy(TESTS / "qml/settingsapp/keyboard.qml", tmp / "keyboard.qml")
        shutil.copy(TESTS / "qml/TestRun.qml", tmp / "TestRun.qml")
        code, out = run(["env", "-u", "WAYLAND_DISPLAY", "-u", "DISPLAY", *env, "QT_QPA_PLATFORM=offscreen", f"DRIFT_HOME={home}", f"DRIFT_BIN={drift_bin}",
                         f"DRIFT_DISPLAYS={TESTS.parent / 'bin/drift-displays'}", f"DRIFT_DISPLAYS_STATE={home / 'displays'}", "qs", "-p", str(tmp / "keyboard.qml")], 60)
        headless_result("settings pages with the keyboard only (wallpaper, night light, displays)", out, errors=HEADLESS_ERRORS + r"|Cannot assign")
        # The welcome page of a home with no settings.json.
        with temp_home(None) as env:
            home = Path(env[0].split("=", 1)[1])
            binds = [{"modmask": 64, "key": key, "keycode": 0, "description": what, "submap": ""}
                     for key, what in (("Space", "launcher (tap Super)"), ("comma", "Drift settings"))]
            (home / "stubs/hyprctl").write_text(f"#!/bin/sh\ncase \"$*\" in\n*binds*) echo '{json.dumps(binds)}' ;;\n*) echo '[]' ;;\nesac\n")
            (home / "stubs/hyprctl").chmod(0o755)
            (home / ".local/bin/drift").write_text(f'#!/bin/sh\nexec "{TESTS.parent / "bin/drift"}" "$@"\n')
            shutil.copy(TESTS / "qml/settingsapp/welcome.qml", tmp / "welcome.qml")
            shutil.copy(TESTS / "qml/TestRun.qml", tmp / "TestRun.qml")
            code, out = run(["env", "-u", "WAYLAND_DISPLAY", "-u", "DISPLAY", *env, "QT_QPA_PLATFORM=offscreen", f"DRIFT_HOME={home}", "qs", "-p", str(tmp / "welcome.qml")], 60)
            headless_result("welcome page (keys as bound, no location chosen, keyboard only)", out, errors=HEADLESS_ERRORS + r"|Cannot assign")
            last = home / ".local/state/drift/settings/last-page"
            if last.is_file() and last.read_text() == "welcome":
                report("FAIL", "welcome page: kept as the page the settings app opens on")


# Hyprland as fit.js asks it: one monitor with the bar's 55 px reserved, the window floating on it.
# While $HOME/hold is there it is slow to say where the window is; $HOME/asked: it was asked.
WINDOW_HYPRCTL = """#!/bin/sh
case "$*" in
*clients*) : >"$HOME/asked"; while [ -e "$HOME/hold" ]; do sleep 0.05; done
    echo '[{"class":"drift-settings","mapped":true,"monitor":0,"floating":true,"fullscreen":0}]' ;;
*monitors*) cat "$HOME/monitors.json" ;;
*) echo '[]' ;;
esac
"""


def run_settings_window(reg):
    """The real surfaces/settings/shell.qml in a floating window on a headless sway: it opens
    large and inside the work area, and a size given by a drag is there again after closing and
    opening, on a monitor of that size only."""
    fails = []

    def expect(what, got, want):
        if got != want:
            fails.append(f"{what}: {got}, not {want}")

    with temp_home({}, compositor=True) as args:
        env = dict(os.environ)
        env.update(a.split("=", 1) for a in args)
        home = Path(env["HOME"])
        (home / "rt").mkdir(mode=0o700)
        env.update(XDG_RUNTIME_DIR=str(home / "rt"), XDG_STATE_HOME=str(home / ".local/state"), XDG_CACHE_HOME=str(home / ".cache"),
                   QS_APP_ID="drift-settings", DBUS_SESSION_BUS_ADDRESS=f"unix:path={home}/no-session-bus")
        (home / "stubs/hyprctl").write_text(WINDOW_HYPRCTL)
        (home / "stubs/hyprctl").chmod(0o755)
        shell = str(SURFACES / "settings/shell.qml")
        kept = home / ".local/state/drift/settings/window.json"
        # Part of the sway package (deps.json).
        msg = str(Path(shutil.which("sway") or "sway").with_name("swaymsg"))
        ipc = next(Path(env["WAYLAND_DISPLAY"]).parent.glob("sway-ipc*"), None)
        if not ipc:
            report("FAIL", "settings window: no headless sway")
            return

        def sway(*words):
            return subprocess.run([msg, "-s", str(ipc), *words], capture_output=True, text=True, timeout=10).stdout

        def window():
            def walk(n):
                if n.get("app_id") == "drift-settings":
                    return (n["rect"]["width"], n["rect"]["height"])
                return next((r for c in n.get("nodes", []) + n.get("floating_nodes", []) if (r := walk(c))), None)
            return walk(json.loads(sway("-t", "get_tree")))

        def until(cond, seconds=15):
            end = time.monotonic() + seconds
            while not (got := cond()) and time.monotonic() < end:
                time.sleep(0.05)
            return got

        def screen(w, h):
            sway(f"output * mode --custom {w}x{h}")
            (home / "monitors.json").write_text(json.dumps([{"id": 0, "name": "HEADLESS-1", "focused": True, "width": w, "height": h, "scale": 1, "transform": 0, "reserved": [0, 55, 0, 0]}]))

        @contextmanager
        def opened(log, **more):
            with open(home / log, "w") as out:
                proc = subprocess.Popen(["qs", "-p", shell], env={**env, **more}, cwd=home, stdout=out, stderr=subprocess.STDOUT)
            try:
                size = until(window)
                if not size:
                    raise RuntimeError(f"{log}: no window: " + " | ".join((home / log).read_text().splitlines()[-4:]))
                yield size
                # Closed the way a user does; the file is written before it is gone.
                sway('[app_id="drift-settings"] kill')
                expect(f"{log}: closing ends it", until(lambda: proc.poll() is not None), True)
            finally:
                if proc.poll() is None:
                    proc.kill()
                proc.wait()

        def sizes():
            return json.loads(kept.read_text()) if kept.is_file() else {}

        for rule in ("floating enable", "border none"):
            sway(f'for_window [app_id="drift-settings"] {rule}')
        gap = 12
        screen(2560, 1440)
        try:
            # Its protocol log says when it has taken a size.
            with opened("first", WAYLAND_DEBUG="1") as size:
                expect("2560x1440: opens at", size, (1500, 1100))
                sway('[app_id="drift-settings"] resize set 1300 px 900 px')
                until(lambda: sizes())
                expect("the dragged size is kept", sizes(), {"2560x1440": {"width": 1300, "height": 900}})
                # Closed right after a second drag, before it came to rest, but with the size in the app:
                # sway's tree names it before, and Qt may hand the app a close before a size that came
                # first, which it then never learns.
                sway('[app_id="drift-settings"] resize set 1340 px 920 px')
                expect("the app takes the second size", until(lambda: "set_window_geometry(0, 0, 1340, 920)" in (home / "first").read_text()), True)
            with opened("again") as size:
                expect("closed and opened again", size, (1340, 920))
                # Closed after a drag came to rest, before Hyprland said where the window is.
                (home / "asked").unlink(missing_ok=True)
                (home / "hold").touch()
                sway('[app_id="drift-settings"] resize set 1360 px 940 px')
                expect("Hyprland is asked where the window is", until((home / "asked").exists), True)
            (home / "hold").unlink()
            with opened("third") as size:
                expect("closed while Hyprland was asked and opened again", size, (1360, 940))
            for w, h in ((1920, 1080), (1280, 800)):
                screen(w, h)
                with opened(f"{w}x{h}") as size:
                    expect(f"{w}x{h}: opens inside the work area at", size, (min(1500, w - 2 * gap), min(1100, h - 55 - 2 * gap)))
            # Started with a page asked for, as `drift settings [page [words]]` leaves it.
            request = home / "rt/drift/settings/open"
            request.parent.mkdir(parents=True, exist_ok=True)

            def shown():
                out = subprocess.run(["qs", "-p", shell, "ipc", "call", "settings", "state"], env=env, capture_output=True, text=True, timeout=10).stdout
                try:
                    state = json.loads(out)
                except ValueError:
                    return None
                return state["page"], state["row"]

            for name, asked, want in (("page", "driftDock", ("driftDock", "")), ("words", "driftHypr\ngaps", ("driftHypr", "Gaps between windows")),
                                      ("welcome", "welcome", ("welcome", "")), ("last", "", ("driftHypr", ""))):
                request.write_text(asked)
                with opened(name):
                    until(lambda: shown() == want, 8)
                    expect(f"asked for {asked!r}, it opens at", shown(), want)
                    expect(f"{asked!r} is asked for once", request.read_text(), "")
            expect("opening alone keeps no size", sizes(), {"2560x1440": {"width": 1360, "height": 940}})
        except RuntimeError as e:
            fails.append(str(e))
        logs = "\n".join((home / n).read_text() for n in ("first", "again", "third", "1920x1080", "1280x800") if (home / n).is_file())
        errors = [l for l in logs.splitlines() if re.search(r"ReferenceError|TypeError|is not a type|Cannot assign", l)]
    if fails or errors:
        report("FAIL", "settings window: " + "; ".join(fails + errors[:5]))
    else:
        report("ok", "settings window: opens large inside the work area of 2560x1440, 1920x1080 and 1280x800, a dragged size survives closing and opening")


def real_settings(reg):
    """A settings.json on real-shaped content: every part's switches the other way and
    every number one up from its default, so no page shows only its defaults."""
    store = {"$version": 1}
    for p in all_parts(reg):
        if not p.get("store"):
            continue
        defaults, _ = read_defaults(PARTS / p["id"] / "defaults.js")
        own = {}
        for k, d in (defaults or {}).items():
            if isinstance(d, bool):
                own[k] = not d
            elif isinstance(d, (int, float)):
                own[k] = d + 1
        if own:
            store[p["store"]] = own
    # The workspace blocks of the fixture's three monitors and one not connected now, stored by
    # description.
    mons = [*json.loads((TESTS / "fixtures/real/monitors-3.json").read_text()), *json.loads((TESTS / "fixtures/real/monitors-gone.json").read_text())]
    store.setdefault("driftWorkspaces", {})["monitors"] = [{"desc": m["description"], "default": 1} for m in mons]
    return store


def run_settings_layout(reg, scale):
    """drift · Settings' every page laid out on real-shaped content (tests/fixtures/real):
    at 720, 800, 1100 and 1500 px, at one QT_SCALE_FACTOR."""
    with tempfile.TemporaryDirectory(prefix="drift-layout-") as tmp:
        for f in (SURFACES / "settings").iterdir():
            if f.name != "shell.qml":
                os.symlink(f.resolve(), Path(tmp) / f.name)
        shutil.copy(TESTS / "qml/settingslayout/shell.qml", Path(tmp) / "shell.qml")
        store = real_settings(reg)
        with temp_home({k: v for k, v in store.items() if k != "$version"}) as env:
            home = Path(env[0].split("=", 1)[1])
            stubs = home / "stubs"
            # The stand-in answers the socket too (hyprstub runs it from the stubs folder).
            shutil.copy(TESTS / "fixtures/real/hyprctl", stubs / "hyprctl")
            shutil.copy(TESTS / "fixtures/real/monitors-3.json", stubs / "monitors-3.json")
            (stubs / "hyprctl").chmod(0o755)
            # A cursor theme named like Bibata's right-hand ones, with an arrow and a hand: the
            # name beside both pictures at 720 px.
            import struct
            cursor = (b"Xcur" + struct.pack("<3I", 16, 0x10000, 1) + struct.pack("<3I", 0xFFFD0002, 32, 28)
                      + struct.pack("<9I", 36, 0xFFFD0002, 32, 1, 4, 4, 0, 0, 0) + struct.pack("<I", 0xFF3060C0) * 16)
            for name in ("left_ptr", "hand2"):
                (home / ".icons/Bibata-Original-Classic-Right/cursors").mkdir(parents=True, exist_ok=True)
                (home / f".icons/Bibata-Original-Classic-Right/cursors/{name}").write_bytes(cursor)
            fixture = f"DRIFT_FIXTURE_MONITORS={TESTS / 'fixtures/real/monitors-3.json'}"
            displays = [f"DRIFT_DISPLAYS={TESTS.parent / 'bin/drift-displays'}", f"DRIFT_DISPLAYS_STATE={home / 'displays'}"]
            code, out = run(["env", "-u", "WAYLAND_DISPLAY", "-u", "DISPLAY", *env, "QT_QPA_PLATFORM=offscreen", fixture, *displays, f"QT_SCALE_FACTOR={scale}", f"DRIFT_HOME={home}", "qs", "-p", str(Path(tmp) / "shell.qml")], 180)
            headless_result(f"headless settings layout on real content (every page at 720, 800, 1100, 1500 px, scale {scale})", out)


# Settings → Bar → Layout with real pointer and key events (tests/qml/settingsapp/layout.qml, QtTest):
# a laptop's layout (layouts.json `laptopEditor`), the settings window offscreen at 2560 px
# wide and at its normal size.


def run_layout_editor():
    for size in ("2560x1440", "1100x860"):
        with tempfile.TemporaryDirectory(prefix="drift-layout-") as tmp, temp_home({"driftBar": layouts()["laptopEditor"]}) as env:
            for f in (SURFACES / "settings").iterdir():
                if f.name != "shell.qml":
                    os.symlink(f.resolve(), Path(tmp) / f.name)
            shutil.copy(TESTS / "qml/settingsapp/layout.qml", Path(tmp) / "shell.qml")
            shutil.copy(TESTS / "qml/TestRun.qml", Path(tmp) / "TestRun.qml")
            code, out = run(["env", "-u", "WAYLAND_DISPLAY", "-u", "DISPLAY", *env, "QT_QPA_PLATFORM=offscreen", f"DRIFT_WINDOW={size}",
                             "qs", "-p", str(Path(tmp) / "shell.qml")], 60)
        headless_result(f"headless bar layout editor at {size} (drag, clicks, keyboard)", out, errors=HEADLESS_ERRORS)


def run_try():
    """`drift try` from end to end (tests/try/check.py) on a headless sway that draws on the graphics
    card, which a nested Hyprland needs from the desktop around it; without a card, a sandbox or a
    Hyprland it is a WARN: the rest of `drift try` is in the unit tests."""
    if not list(Path("/dev/dri").glob("renderD*")):
        report("WARN", "drift try: not run: no graphics card here")
        return
    with tempfile.TemporaryDirectory(prefix="drift-try-test-") as tmp:
        home = Path(tmp) / "home"
        (home / ".config/drift").mkdir(parents=True)
        (home / ".config/drift/settings.json").write_text('{"$version": 1}')
        (home / "drift-try-marker").touch()
        fonts = Path.home() / ".local/share/fonts"
        if fonts.is_dir():
            (home / ".local/share").mkdir(parents=True)
            os.symlink(fonts, home / ".local/share/fonts")
        with headless_sway(tmp, more='output HEADLESS-1 resolution 1920x1200\nfor_window [app_id=".*"] floating enable, border none\n', renderer="gles2") as sock:
            if not sock:
                return
            code, out = run([sys.executable, str(TESTS / "try/check.py"), sock, str(home)], 300)
    skip = re.search(r"DRIFT-TEST SKIP (.+)", out)
    if skip:
        report("WARN", f"drift try: not run: {skip[1]}")
        return
    headless_result("drift try (a nested session in its sandbox on a headless compositor)", out)


def run_selftest():
    code, out = run([sys.executable, str(TESTS / "selftest.py")], 600)
    if code == 0:
        report("ok", "self-test (sandboxed install): " + out.strip().splitlines()[-1])
    else:
        names = [l for l in out.splitlines() if l.startswith("FAIL ") and not l.startswith("FAIL  ")]
        report("FAIL", "self-test:\n" + "\n".join(names) + "\n...\n" + out[-2500:])


# `drift test <name>`. Longest first (the times a run prints at its end): a run starts them in this
# order, as many at once as pool_size allows, and a long one started late sets the run's length.
STATIC = ("unit", "selftest")
SUITES = {
    "selftest": run_selftest,
    "popoutlayout": lambda: run_popout_layout(registry(), "1"),
    "popoutlayout2x": lambda: run_popout_layout(registry(), "2"),
    "surfacelayout": lambda: run_surface_layouts("1"),
    "surfacelayout2x": lambda: run_surface_layouts("2"),
    "unit": run_unit,
    "try": run_try,
    "notifications": lambda: run_notifications(registry()),
    "settingsapp": lambda: run_settings_app(registry()),
    "settingskeys": lambda: run_settings_keys(registry()),
    "barlayout": run_layout_editor,
    "examples": lambda: run_examples(registry()),
    "settingslayout": lambda: run_settings_layout(registry(), "1"),
    "settingslayout2x": lambda: run_settings_layout(registry(), "2"),
    "settingswindow": lambda: run_settings_window(registry()),
    "osd": lambda: run_osd(registry()),
    "barseparators": lambda: run_bar_separators(registry()),
    "power": lambda: run_power(registry()),
    "motion": run_motion,
    "calm": run_calm,
    "probe": lambda: probe_configs(registry()),
    "polkit": lambda: run_polkit(registry()),
    "greeter": lambda: run_greeter(registry()),
    "clipboard": lambda: run_clipboard(registry()),
    "switcher": lambda: run_switcher(registry()),
    "overview": lambda: run_overview(registry()),
    "launcher": lambda: run_launcher(registry()),
    "dockmenu": lambda: run_dock_menu(registry()),
    "dock": lambda: run_dock(registry()),
    "bar": lambda: run_bar(registry()),
    "barnarrow": lambda: run_bar_narrow(registry()),
    "bardefault": lambda: run_bar_default(registry()),
    "barbusy": lambda: run_bar_busy(registry()),
    "barkeys": lambda: run_bar_keys(registry()),
    **{f"barbaseline{s}": (lambda s=s: run_baseline(registry(), s)) for s in BAR_SIZES},
    "newapp": run_new_app,
    "services": run_services,
    "wifiprompt": run_wifi_prompt,
    "bluetooth": run_bluetooth,
    "powerprofiles": run_powerprofiles,
    "barhost": lambda: run_barhost(registry()),
    "hyprevents": lambda: run_hypr_events(registry()),
    "settings": lambda: run_shell_tests(registry()),
    "shells": lambda: run_shells(registry()),
}


# A surface's own test: tests/qml/<qs>/shell.qml, the one `drift new surface` writes (it lies
# beside every other suite, no longer in the surface's folder).
def own_test(qs):
    return TESTS / "qml" / qs / "shell.qml"


def run_own(qs):
    """tests/qml/<qs>/shell.qml with the surface's files (its kit and parts links too) linked in
    next to it, on a headless sway of its own: its suite is named after the surface."""
    with tempfile.TemporaryDirectory(prefix=f"drift-{qs}-") as tmp, temp_home({}, compositor=True) as env:
        for f in (SURFACES / qs).iterdir():
            if f.name != "shell.qml":
                os.symlink(f.resolve(), Path(tmp) / f.name)
        for f in own_test(qs).parent.iterdir():
            os.symlink(f.resolve(), Path(tmp) / f.name)
        # The one step runner: a test of its own waits for what it checks like every suite.
        if not (Path(tmp) / "TestRun.qml").exists():
            shutil.copy(TESTS / "qml/TestRun.qml", Path(tmp) / "TestRun.qml")
        code, out = run(["env", *env, "qs", "-p", str(Path(tmp) / "shell.qml")], 40)
    headless_result(f"headless {qs} (tests/qml/{qs}/shell.qml)", out)


# Every runner replaces a surface's shell.qml with its test, so no suite loaded the real ones:
# the bar's loads the Wi-Fi and Bluetooth prompts and the Bluetooth switch. A ReferenceError there reached the desktop unseen.
SHELL_SECONDS = 6
SHELL_SCRIPT = """export DBUS_SYSTEM_BUS_ADDRESS="$DBUS_SESSION_BUS_ADDRESS"
pids=
for d in "$@"; do qs -p "$d/shell.qml" >"$d.log" 2>&1 & pids="$pids $!"; done
# Every surface answers `state` on its own target (SurfaceIpc), asked until it does.
for d in "$@"; do (for i in $(seq 20); do qs -p "$d/shell.qml" ipc call "${d##*/}" state >"$d.state" 2>&1; grep -q '^{' "$d.state" && break; sleep 0.25; done) & done
sleep "$DRIFT_SHELL_SECONDS"
kill $pids 2>/dev/null
wait
"""


def run_shells(reg):
    """Every surfaces/*/shell.qml as it runs on the desktop, all at once on one headless sway with a
    bus of its own that is both the session and the system bus (the notification server, the polkit,
    Wi-Fi and Bluetooth agents and the tray register there, never on the machine's). Each runs
    SHELL_SECONDS and must load with no runtime error."""
    if not shutil.which("dbus-run-session"):
        report("FAIL", "real shells: dbus-run-session missing (package dbus); never run against the session bus")
        return
    names = sorted(d.name for d in SURFACES.iterdir() if (d / "shell.qml").is_file())
    with tempfile.TemporaryDirectory(prefix="drift-shells-") as tmp, temp_home({}, compositor=True) as env:
        if not any(e.startswith("QT_QPA_PLATFORM=wayland") for e in env):
            return  # no sway: temp_home reported it
        dirs = []
        for name in names:
            d = Path(tmp) / name
            d.mkdir()
            for f in (SURFACES / name).iterdir():
                if f.name != "tests":
                    os.symlink(f.resolve(), d / f.name)
            dirs.append(str(d))
        (Path(tmp) / "bus.conf").write_text(PRIVATE_BUS)
        run(["dbus-run-session", f"--config-file={tmp}/bus.conf", "--", "env", "-u", "HYPRLAND_INSTANCE_SIGNATURE", *env,
             f"DRIFT_SHELL_SECONDS={SHELL_SECONDS}", "sh", "-c", SHELL_SCRIPT, "sh", *dirs], SHELL_SECONDS + 60)
        logs = {name: (Path(tmp) / f"{name}.log").read_text(errors="replace") if (Path(tmp) / f"{name}.log").is_file() else ""
                for name in names}
        states = {name: (Path(tmp) / f"{name}.state").read_text(errors="replace").strip() if (Path(tmp) / f"{name}.state").is_file() else ""
                  for name in names}
    bad = []
    for name, out in logs.items():
        errs = [l.strip() for l in out.splitlines() if re.search(HEADLESS_ERRORS, l) and not re.search(NO_DAEMON, l)
                and not (KNOWN_LOOP and re.search(KNOWN_LOOP, l))]
        if "Configuration Loaded" not in out:
            bad.append(f"{name}: did not load: " + (" | ".join(errs[:3]) or " | ".join(out.strip().splitlines()[-3:])))
        elif errs:
            bad.append(f"{name}: " + "; ".join(errs[:3]))
        try:
            ok = json.loads(states[name]).get("target") == name
        except ValueError:
            ok = False
        if not ok:
            bad.append(f"{name}: `ipc call {name} state` answered {states[name][:120]!r}, not its JSON (SurfaceIpc)")
    if bad:
        report("FAIL", "real shells (surfaces/*/shell.qml): " + " || ".join(bad))
    else:
        report("ok", f"real shells: {len(names)} surfaces/*/shell.qml load with no runtime error and answer `state` (the bar's prompts too)")


def own_suites():
    """{surface: its run} for every part's surface with a test of its own and no suite in SUITES."""
    out = {}
    for f in sorted(PARTS.glob("*/part.json")):
        try:
            qs = json.loads(f.read_text()).get("qs")
        except (OSError, ValueError):
            continue
        if qs and qs not in SUITES and own_test(qs).is_file():
            out[qs] = lambda qs=qs: run_own(qs)
    return out


SUITES.update(own_suites())


# The hooks: lint plus the suites the files can break (`suites_for`), pre-commit for the staged files,
# pre-push for what the branch changes since origin/main (the push gate, docs/PROCESS.md → Two
# lanes); `drift test` by hand, `--commit` (DRIFT_FULL_GATE=1) and the daily run run everything. ALL: every suite. Longest prefix wins; a file under
# none of them runs everything, so a new folder is never left untested.
ALL = None
LINT_ONLY = ()
# The bar's runs, split so they go side by side.
BAR = ("bar", "barnarrow", "bardefault", "barseparators", "barbusy", "barkeys", "barbaselinesmall", "barbaselinenormal", "barbaselinelarge", "popoutlayout", "popoutlayout2x")
# The surfaces on real-shaped content, a run for each scale.
LAYOUTS = ("surfacelayout", "surfacelayout2x")
PAGES = ("settingsapp", "settingskeys", "settingslayout", "settingslayout2x")
PART_BASE = ("unit", "selftest", "probe", *BAR, "barhost", *PAGES)


def declared_suites(pid):
    """The suites a part's part.json `suites` names."""
    try:
        return tuple(json.loads((PARTS / pid / "part.json").read_text()).get("suites", []))
    except (OSError, ValueError):
        return ()


IMPORT_PART = re.compile(r'^\s*import\s+"(?:\.\./)*parts/(\w+)', re.M)


@lru_cache(maxsize=1)
def imported_suites():
    """{part id: suites} from the test files under tests/qml that import a part's folder or file
    (`import "parts/<id>"`), each test file mapped to its suites by PREFIXES: the push gate
    runs the power suite for Quick Settings, whose power page tests/qml/power/quicksettings.qml loads."""
    out = {}
    for f in sorted((TESTS / "qml").rglob("*")):
        if f.suffix not in (".qml", ".js") or not f.is_file() or f.is_symlink() or any(p.is_symlink() for p in f.parents):
            continue
        rel = f.relative_to(TESTS.parent).as_posix()
        hits = [p for p in PREFIXES if rel == p or (p.endswith("/") and rel.startswith(p))]
        names = PREFIXES[max(hits, key=len)] if hits else ALL
        if names is ALL:
            continue  # a test no rule maps: a change to it runs everything anyway
        for pid in IMPORT_PART.findall(f.read_text(errors="replace")):
            out.setdefault(pid, {}).update(dict.fromkeys(names))
    return {pid: tuple(names) for pid, names in out.items()}


def part_suites(pid):
    """The suites a part's code also runs in, not named after it: the test files that import it
    and its part.json `suites` (what no import shows: a surface that loads it)."""
    return tuple(dict.fromkeys(imported_suites().get(pid, ()) + declared_suites(pid)))


@lru_cache(maxsize=1)
def core_links():
    """{a part's file or folder: the repo path linked to it} from the parts' part.json `links`:
    parts/style/defaults.js is kit/qs/ui-defaults.js, so a change to it is a kit change."""
    out = {}
    for f in sorted(PARTS.glob("*/part.json")):
        try:
            links = json.loads(f.read_text()).get("links", {})
        except (OSError, ValueError):
            continue
        for link, target in links.items():
            dst = os.path.normpath(os.path.join(os.path.dirname(link), target))
            if dst.startswith("parts/"):
                out.setdefault(dst, link)
    return out


# shells: every surface's real shell.qml.
SURFACE_BASE = ("unit", "selftest", "probe", "shells")
# Its drawing alone: no command reads it.
SURFACE_QML = ("unit", "shells")
# The surfaces surfacelayout lays out (SURFACE_LAYOUTS): an edit of one runs it too.
LAYOUT_SURFACES = tuple(n for n in SURFACE_LAYOUTS if n != "prompts")


@lru_cache(maxsize=1)
def surface_parts():
    """{surfaces/ folder: the part whose `qs` it is}."""
    out = {}
    for f in sorted(PARTS.glob("*/part.json")):
        try:
            qs = json.loads(f.read_text()).get("qs")
        except (OSError, ValueError):
            continue
        if qs:
            out.setdefault(qs, f.parent.name)
    return out
PREFIXES = {
    "docs/": LINT_ONLY, "README.md": LINT_ONLY, "CLAUDE.md": LINT_ONLY, "AGENTS.md": LINT_ONLY, "skills/": LINT_ONLY,
    ".github/": LINT_ONLY, ".gitignore": LINT_ONLY,
    "kit/": ALL,
    "bin/drift_lib/testing.py": ALL,
    # settingsapp runs bin/drift (update), drift-autostart, drift-default-apps and drift-displays.
    "bin/": ("unit", "selftest", "settingsapp", "settingskeys"),
    "parts/bluetooth/drift-bt-agent": ("unit", "selftest", "bluetooth"),
    "bin/drift_lib/trying.py": ("unit", "selftest", "try"), "bin/drift_lib/wayland.py": ("unit", "try"),
    "session/try/": ("unit", "try"), "tests/try/": ("try",),
    "hooks/": ("unit",),
    "hypr/": ("unit", "selftest"), "session/": ("unit", "selftest"), "systemd/": ("unit", "selftest"),
    "config/": ("unit", "selftest"), "theming/": ("unit", "selftest"), "deps.json": ("unit", "selftest"), "schemas/": ("unit", "selftest"),
    # The drop-in template is a user's widget in the bar and the settings app.
    "templates/": ("selftest", *BAR, "settingsapp", "settingskeys"),
    # The example widgets, as a user's too.
    "examples/": ("unit", "selftest", "examples"), "tests/qml/examples/": ("examples",),
    "tests/unit/": ("unit",), "tests/selftest.py": ("selftest",),
    # The checks in a nested Hyprland (showcase_checks): no suite runs them.
    "tests/showcase/": LINT_ONLY,
    # The install proof in containers: by hand; a unit test reads its rules and the README it follows.
    "tests/install/": ("unit",),
    "tests/qml/shell.qml": ("motion",), "tests/qml/motion/": ("motion",),
    "tests/qml/services.qml": ("services",), "tests/qml/services/": ("services",), "tests/qml/weather-auto/": ("services",),
    "tests/qml/settings.qml": ("settings",), "tests/qml/settings/": ("settings",), "tests/qml/outside.qml": ("settings",),
    "tests/qml/wifi/": ("wifiprompt",), "tests/qml/bluetooth/": ("bluetooth",), "tests/qml/powerprofiles/": ("powerprofiles",), "tests/qml/notify/": ("notifications",), "tests/qml/settingsapp/": ("settingsapp", "settingskeys", "barlayout"), "tests/qml/settingslayout/": ("settingslayout", "settingslayout2x"), "tests/fixtures/": ("settingslayout", "settingslayout2x"),
    "tests/qml/bar/": BAR,
    "tests/qml/surfacelayout/popouts.qml": ("popoutlayout", "popoutlayout2x"),
    **{f"tests/qml/surfacelayout/{n}.qml": LAYOUTS for n in SURFACE_LAYOUTS},
    "tests/qml/surfacelayout/": ("popoutlayout", "popoutlayout2x", *LAYOUTS, "notifications"), "tests/qml/powerprofiles/fake_power.py": ("powerprofiles", "popoutlayout", "popoutlayout2x"), "tests/fixtures/real/": ("settingslayout", "settingslayout2x", "popoutlayout", "popoutlayout2x", *LAYOUTS, "switcher", "launcher", "notifications"),
    **{f"tests/qml/{n}/": (n,) for n in ("barhost", "calm", "clipboard", "osd", "polkit", "greeter", "power", "switcher", "launcher", "hyprevents", "dockmenu", "overview", "dock", "newapp")},
    # The stand-ins of the three-monitor suites.
    "tests/qml/StandInPanel.qml": ("switcher", "launcher", "overview", "dock", *LAYOUTS),
    "tests/qml/standins.js": ("switcher", "launcher", "overview", "dock", *LAYOUTS),
    "tests/qml/fake_hypr.py": ("switcher", "launcher", "hyprevents", "overview", "dock", *LAYOUTS),
}


@lru_cache(maxsize=1)
def page_types():
    """The types the settings pages draw: which of a part's own files are among them."""
    pages = [*PARTS.glob("*/Settings.qml"), *(SURFACES / "settings").rglob("*.qml")]
    return frozenset(re.findall(r"\b([A-Z]\w*)\s*\{", " ".join(p.read_text() for p in pages)))


def part_base(pid, name):
    """The suites a file of a part can break, whatever the part. Its drawing (*.qml) runs where it is
    drawn: a settings page in the settings app, the rest in the bar, and in the settings app too
    when a page names it. Everything else (part.json, defaults, programs) is also read by the
    commands: selftest and probe. The full run on main covers what a change does beyond that."""
    if not name.endswith(".qml"):
        return PART_BASE
    if name == "Settings.qml":
        return ("unit", *PAGES)
    return ("unit", *BAR, "barhost", *(PAGES if name[:-4] in page_types() else ()))


def suites_of(path):
    """The suites one repo-relative path can break: a tuple (empty: lint only) or ALL."""
    bits = path.split("/")
    linked = [d for d in core_links() if path == d or path.startswith(d + "/")]
    if linked:
        return suites_of(core_links()[linked[0]] + path[len(linked[0]):])
    if bits[0] in ("parts", "surfaces") and len(bits) > 2 and path.endswith(".md"):
        return LINT_ONLY  # a part's README.md: nothing runs it
    if bits[0] in ("parts", "surfaces") and len(bits) > 2:
        base = part_base(bits[1], bits[-1]) if bits[0] == "parts" else SURFACE_QML if path.endswith(".qml") else SURFACE_BASE
        extra = part_suites(bits[1]) if bits[0] == "parts" else declared_suites(surface_parts().get(bits[1], ""))
        own = (bits[1],) if bits[1] in SUITES else ()
        laid = LAYOUTS if bits[0] == "surfaces" and bits[1] in LAYOUT_SURFACES else ()
        return tuple(dict.fromkeys(base + own + extra + laid))
    hits = [p for p in PREFIXES if path == p or (p.endswith("/") and path.startswith(p))]
    if not hits and bits[:2] == ["tests", "qml"] and len(bits) > 3 and own_test(bits[2]).is_file() and bits[2] in SUITES:
        return (bits[2],)  # a surface's own test: its suite
    return PREFIXES[max(hits, key=len)] if hits else ALL


def suites_for(paths):
    """(suites in SUITES order, None) for changed paths, or (ALL, the first path that needs them)."""
    want = set()
    for path in paths:
        got = suites_of(path)
        if got is ALL:
            return ALL, path
        want.update(got)
    return [n for n in SUITES if n in want], None


def staged_paths():
    """The files the commit being made changes. The hook's git environment stays: it names the
    index being committed (`git commit -a` and partial commits use a temporary one)."""
    out = subprocess.run(["git", "diff", "--cached", "--name-only", "--no-renames", "-z"],
                         capture_output=True, text=True, cwd=TESTS.parent).stdout
    return [p for p in out.split("\0") if p]


# What the pre-push hook compares a pushed commit with: the files it changes since it left
# main are the ones whose suites run. As fetched last: an older main only adds files, never hides one.
GATE_BASE = "origin/main"


def changed_paths(sha, base=GATE_BASE):
    """The files `sha` changes since it left `base` (their merge base: a branch that merged main
    lists only its own changes); None when there is no base to compare with."""
    if not git_out("rev-parse", "--verify", "-q", f"{base}^{{commit}}"):
        return None
    out = git_out("diff", "--name-only", "--no-renames", "-z", f"{base}...{sha}")
    return None if out is None else [p for p in out.split("\0") if p]


SECONDS = {}  # suite -> how long its last run took


# The limit for memory, beside the one for how many suites run at once: with less than this much of it
# free no further suite starts until one has ended (a full run holds about 4 GB at its peak, and a
# game, a build or another run may be beside it). One suite always runs, so a run never stands still.
MEMORY_FREE = 4 * 2 ** 30
running = 0  # the suites that run now
counting, memory_turn = threading.Lock(), threading.Lock()


def memory():
    """(bytes free for programs, bytes there are); a machine that does not say has enough."""
    try:
        kb = dict(re.findall(r"^(MemAvailable|MemTotal): +(\d+) kB", Path("/proc/meminfo").read_text(), re.M))
        return int(kb["MemAvailable"]) * 1024, int(kb["MemTotal"]) * 1024
    except (OSError, KeyError):
        return MEMORY_FREE, MEMORY_FREE


def memory_short():
    """Less is free than DRIFT_TEST_FREE_GB (4), or than a quarter of a small machine's memory."""
    free, total = memory()
    try:
        return free < float(os.environ["DRIFT_TEST_FREE_GB"]) * 2 ** 30
    except (KeyError, ValueError):
        return free < min(MEMORY_FREE, total // 4)


def run_suite(name):
    global running
    before = getattr(common.local, "fails", 0)
    # One at a time decides: the next one sees what this one has begun to take.
    with memory_turn:
        said = False
        while running and memory_short():
            if not said:
                print(f"little memory free: {name} waits for a suite to end", flush=True)
                said = True
            time.sleep(1)
        with counting:
            running += 1
    start = time.monotonic()
    try:
        SUITES[name]()
    finally:
        with counting:
            running -= 1
    SECONDS[name] = time.monotonic() - start
    return getattr(common.local, "fails", 0) > before


# Machine-wide test slots: every run of lint and suites (a plain `drift test`, and the one
# inside a clean copy that --staged, --commit, --changed, --fresh and the hooks start) takes one
# before it starts a compositor or qs, so parallel runs (several sessions, a gate, the daily run)
# queue instead of starving each other into timing failures. N = cores // 8, at least 1;
# DRIFT_TEST_SLOTS overrides it. A run started inside one that holds a slot takes none
# (DRIFT_TEST_SLOT_HELD): no deadlock. flock on an open file: a crash or Ctrl+C frees it.
def slot_count():
    try:
        return max(1, int(os.environ["DRIFT_TEST_SLOTS"]))
    except (KeyError, ValueError):
        return max(1, (os.cpu_count() or 1) // 8)


def slot_dir():
    return Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache")


@contextmanager
def test_slot():
    if os.environ.get("DRIFT_TEST_SLOT_HELD"):
        yield
        return
    n = slot_count()
    folder = slot_dir()
    folder.mkdir(parents=True, exist_ok=True)
    files = [open(folder / f"drift-test-slot.{i}", "a") for i in range(n)]
    try:
        said = False
        while True:
            held = None
            for f in files:
                try:
                    fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)
                    held = f
                    break
                except BlockingIOError:
                    continue
            if held:
                break
            if not said:
                print(f"waiting for a test slot ({n} busy)", flush=True)
                said = True
            time.sleep(0.5)
        os.environ["DRIFT_TEST_SLOT_HELD"] = "1"
        try:
            yield
        finally:
            os.environ.pop("DRIFT_TEST_SLOT_HELD", None)
    finally:
        for f in files:
            f.close()


def pool_size(n):
    """How many of `n` suites one run starts at once: its share of the cores, so the test slots
    together do not overcommit the machine (two slots of 16 threads each started ~30 suites
    at once on 16 cores, and suites flaked under the load)."""
    return max(1, min(n, (os.cpu_count() or 2) // slot_count()))


def run_parallel(names):
    """The names of the suites that failed."""
    # Each suite has its own temp home and processes; they spend most of their time waiting.
    with ThreadPoolExecutor(max_workers=pool_size(len(names))) as pool:
        return [n for n, bad in zip(names, pool.map(run_suite, names)) if bad]


# The full runs that passed: the trees they tested, one a line, newest last. The hooks and
# `drift test` skip a full run on a tree that passed; the code is what changes between runs, the
# machine rarely (`--force` for that). Several trees, so `drift doctor` can say whether the code
# `drift update` pulled (a merge of a tested branch) passed here.
PASSED = DRIFT_STATE / "test-passed"
PASSED_KEEP = 50


def work_tree():
    """The tree of the working copy as it is (tracked and new files, .gitignore left out), through a
    throwaway index: the real one (a hook's partial commit) stays untouched. None outside git."""
    repo = TESTS.parent
    with tempfile.TemporaryDirectory(prefix="drift-tree-") as tmp:
        env = git_env(GIT_INDEX_FILE=str(Path(tmp) / "index"))
        for args in (["read-tree", "HEAD"], ["add", "-A"]):
            if subprocess.run(["git", *args], cwd=repo, env=env, capture_output=True).returncode:
                return None
        out = subprocess.run(["git", "write-tree"], cwd=repo, env=env, capture_output=True, text=True)
        return out.stdout.strip() or None


def in_clean_copy():
    """True in the run `test_in_clean_copy` (or the daily run) started: its tree is what was committed."""
    return os.environ.get("DRIFT_CLEAN_COPY") == "1"


def stamps():
    """{tree: clean}, oldest first. A line is `<tree>` (a working-copy run, which read the ignored
    files on disk too) or `<tree> clean` (a run in a clean copy of the tree)."""
    try:
        lines = PASSED.read_text().splitlines()
    except OSError:
        return {}
    out = {}
    for line in lines:
        parts = line.split()
        if parts:
            out[parts[0]] = out.get(parts[0], False) or parts[1:] == ["clean"]
    return out


def passed_trees():
    return list(stamps())


def passed_before(tree, clean=False):
    """Did the full run pass on this tree? With clean, only a run in a clean copy counts: a working
    copy's pass may depend on an ignored file the tree does not hold."""
    s = stamps()
    return tree is not None and tree in s and (s[tree] or not clean)


def mark_passed(tree, clean=None):
    """Stamp a tree; clean (default: this is a clean-copy run) is never lost on a later plain run."""
    clean = in_clean_copy() if clean is None else clean
    s = stamps()
    clean = clean or s.pop(tree, False)
    s.pop(tree, None)
    kept = list(s.items())[-(PASSED_KEEP - 1):] + [(tree, clean)]
    write_atomic(PASSED, "".join(f"{t} clean\n" if c else f"{t}\n" for t, c in kept))


# The commit gate's passes: `<tree> <suite,...>` or `<tree> ALL`, newest last. The push gate
# runs the same suites on the same code again unless it reads here that they passed on that tree.
STAGED_PASSED = DRIFT_STATE / "staged-passed"


def staged_passes():
    """{tree: set of suites (lint included), or ALL}, oldest first."""
    try:
        lines = STAGED_PASSED.read_text().splitlines()
    except OSError:
        return {}
    out = {}
    for line in lines:
        parts = line.split()
        if len(parts) == 2:
            out.pop(parts[0], None)
            out[parts[0]] = ALL if parts[1] == "ALL" else set(parts[1].split(","))
    return out


def mark_staged_passed(tree, names):
    """The commit gate passed lint plus names (ALL: every suite) on tree."""
    s = staged_passes()
    s.pop(tree, None)
    kept = list(s.items())[-(PASSED_KEEP - 1):] + [(tree, ALL if names is ALL else {"lint", *names})]
    write_atomic(STAGED_PASSED, "".join(f"{t} {'ALL' if n is ALL else ','.join(sorted(n))}\n" for t, n in kept))


def staged_covers(tree, names):
    """Did the commit gate already pass lint plus names (ALL: every suite) on tree?"""
    s = staged_passes()
    if tree not in s:
        return False
    return s[tree] is ALL or (names is not ALL and {"lint", *names} <= s[tree])


def unmark_passed(tree):
    """Take a tree's stamp away: its full run failed after all (a showcase check)."""
    s = stamps()
    if s.pop(tree, None) is not None:
        write_atomic(PASSED, "".join(f"{t} clean\n" if c else f"{t}\n" for t, c in s.items()))


def git_out(*args, env=None):
    """git's stdout in the repo, stripped; None when it fails."""
    r = subprocess.run(["git", *args], cwd=TESTS.parent, env=env or git_env(), capture_output=True, text=True)
    return r.stdout.strip() if r.returncode == 0 else None


def staged_commit():
    """(commit, tree) of the index being committed: a commit object nothing points to (git drops it
    later), so a clean copy of it can be checked out. The hook's git environment names the index."""
    tree = git_out("write-tree", env=os.environ)
    if not tree:
        return None, None
    parent = ["-p", "HEAD"] if git_out("rev-parse", "-q", "--verify", "HEAD") else []
    commit = git_out("-c", "user.name=drift test", "-c", "user.email=drift-test@localhost",
                     "commit-tree", tree, *parent, "-m", "drift test --staged", env=os.environ)
    return commit, tree


@contextmanager
def clean_copy(commit, repo=None):
    """A detached worktree of `commit` in a temp folder: only what the commit holds, nothing the
    working copy has on top (a file never added, a change left unstaged). Removed afterwards.
    `repo`: the checkout that holds the commit (default: this one)."""
    repo = repo or TESTS.parent
    tmp = Path(tempfile.mkdtemp(prefix="drift-clean-"))
    copy = tmp / "drift"
    git = ["git", "-c", "core.hooksPath=/dev/null"]
    try:
        r = subprocess.run([*git, "worktree", "add", "--detach", "--quiet", str(copy), commit],
                           cwd=repo, env=git_env(), capture_output=True, text=True)
        if r.returncode:
            raise RuntimeError(f"git worktree add {commit[:10]}: {r.stderr.strip()}")
        yield copy
    finally:
        subprocess.run([*git, "worktree", "remove", "--force", str(copy)], cwd=repo, env=git_env(), capture_output=True)
        shutil.rmtree(tmp, ignore_errors=True)
        subprocess.run([*git, "worktree", "prune"], cwd=repo, env=git_env(), capture_output=True)


# Checks that failed in a push gate and passed when run again alone: one line each.
FLAKY_LOG = DRIFT_STATE / "flaky.log"


def drift_in(copy, args, env):
    """`drift test <args>` of the copy's own code: its exit code and output, printed as it comes."""
    p = subprocess.Popen([sys.executable, str(copy / "bin/drift"), "test", *(["-q"] if common.quiet else []), *args],
                         cwd=copy, env=env, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    out = []
    for line in p.stdout:
        print(line, end="", flush=True)
        out.append(line)
    return p.wait(), "".join(out)


def note_flaky(commit, suites, out, path=None):
    """The failed checks of a first run whose suites passed alone, in flaky.log and as WARNs."""
    path = path or FLAKY_LOG
    checks = [l[6:].strip() for l in out.splitlines() if l.startswith("FAIL  ")] or ["(no FAIL line)"]
    path.parent.mkdir(parents=True, exist_ok=True)
    when = time.strftime("%Y-%m-%d %H:%M:%S")
    with path.open("a") as f:
        for c in checks:
            f.write(f"{when}\t{commit[:10]}\t{' '.join(suites)}\t{c[:300]}\n")
    for c in checks:
        report("WARN", f"flaky: {' '.join(suites)}: {c[:200]} (passed when run again alone; {rel_flaky(path)})")


def rel_flaky(path):
    home = str(Path.home())
    return str(path).replace(home, "~", 1) if str(path).startswith(home) else str(path)


def test_in_clean_copy(commit, args, what, retry=False):
    """`drift test <args>` of the commit's own code, in a clean copy of it; False when it failed.
    The entry point for testing a commit as pushed: the pre-push hook (`drift test --commit`) and
    the pre-commit hook (`--staged`, on a commit of the index). retry (both gates): suites
    that failed run once more, alone, in the same copy; passing then is a WARN (flaky.log), not a
    FAIL. Lint is run again with them: a lint failure stays a failure."""
    print(f"{what}: testing {commit[:10]} in a clean copy", flush=True)
    env = {k: v for k, v in git_env().items() if k not in ("DRIFT_REPO", "DRIFT_HOME")}
    env["DRIFT_CLEAN_COPY"] = "1"
    try:
        with clean_copy(commit) as copy:
            code, out = drift_in(copy, args, env)
            m = re.search(r"^run again while fixing: drift test (.+)$", out, re.M)
            if code and retry and m:
                suites = m.group(1).split()
                print(f"\n{what}: {' '.join(suites)} failed; once more, alone (a check that passes now was a timing flake)", flush=True)
                again, _ = drift_in(copy, ["lint", *suites], env)
                if again == 0:
                    note_flaky(commit, suites, out)
                    code = 0
    except RuntimeError as e:
        report("FAIL", f"{what}: no clean copy: {e}")
        return False
    if code:
        report("FAIL", f"{what}: `drift test` failed in a clean copy of {commit[:10]} (only what is committed; "
                       "a file never added or a change left unstaged is not in it)")
    return code == 0


def test_tools():
    """deps.json's group "test" (sway, lua, qmlformat, node, dbus-run-session), checked before a run:
    a missing one is a WARN that says what goes untested, not a silent skip."""
    from . import deps
    for e in deps.load()["deps"]:
        if e.get("group") == "test" and not deps.present(e):
            report("WARN", f"test tool {e['id']} missing: {e['without'][0].lower() + e['without'][1:]} (`drift deps` installs it)")


def tests(static=False, only=(), staged=False, force=False, commit=None, changed=None):
    """Everything, or the named suites, or (staged) lint plus the suites of the staged files, or
    (commit) everything on that commit, or (changed) lint plus the suites of the files that commit
    changes since main. False for a name that is none. A full run on a tree that passed before is
    skipped unless force. --staged, --commit and --changed test a clean copy, not the working copy."""
    if changed:
        sha = git_out("rev-parse", "--verify", "-q", f"{changed}^{{commit}}")
        if not sha:
            print(f"no commit {changed}")
            return False
        tree = git_out("rev-parse", f"{sha}^{{tree}}")
        if not force and passed_before(tree, clean=True):
            print(f"the full run passed on {sha[:10]}'s code before ({tree[:10]}): skipped")
            return True
        paths = changed_paths(sha)
        names, why = (ALL, None) if paths is None else suites_for(paths)
        if names is ALL:
            print(f"push: every suite ({f'no {GATE_BASE} to compare with' if paths is None else why + ' is under no narrower rule'})")
            args = ["--force"] if force else []
        else:
            print(f"push: lint{''.join(' ' + n for n in names)} ({len(paths)} file(s) changed since {GATE_BASE}; "
                  "the full run is `drift test --fresh` before `drift update`)")
            args = ["lint", *names]
        if not force and staged_covers(tree, names):
            print(f"the commit gate passed the same on {sha[:10]}'s code ({tree[:10]}): skipped")
            return True
        test_in_clean_copy(sha, args, f"commit {sha[:10]}", retry=True)
        return True
    if commit:
        sha = git_out("rev-parse", "--verify", "-q", f"{commit}^{{commit}}")
        if not sha:
            print(f"no commit {commit}")
            return False
        tree = git_out("rev-parse", f"{sha}^{{tree}}")
        if not force and passed_before(tree, clean=True):
            print(f"the full run passed on {sha[:10]}'s code before ({tree[:10]}): skipped (`drift test --force` runs it)")
            return True
        test_in_clean_copy(sha, ["--force"] if force else [], f"commit {sha[:10]}", retry=True)
        return True
    if staged:
        sha, tree = staged_commit()
        if not sha:
            report("FAIL", "staged: git could not write the index as a tree")
            return True
        if not force and passed_before(tree, clean=True):
            print(f"the full run passed on the staged code before ({tree[:10]}): skipped (`drift test --force` runs it)")
            return True
        names, why = suites_for(staged_paths())
        if names is ALL:
            print(f"staged: every suite ({why} is under no narrower rule)")
            args = ["--force"] if force else []
        else:
            print("staged: lint" + "".join(" " + n for n in names) + " (the pre-push hook runs the same on what is pushed)")
            args = ["lint", *names]
        # The same second chance as the push gate: a load flake does not refuse the commit.
        if test_in_clean_copy(sha, args, "staged", retry=True):
            mark_staged_passed(tree, names)
        return True
    # A plain `drift test`: nothing to run when the full run passed on this code.
    full = not only and not static
    tree = work_tree() if full else None
    if full and not force and passed_before(tree, clean=in_clean_copy()):
        print(f"the full run passed on this code before ({tree[:10]}): skipped (`drift test --force` runs it)")
        return True
    unknown = [n for n in only if n != "lint" and n not in SUITES]
    if unknown:
        print(f"no suite {', '.join(unknown)}; there are: lint {' '.join(sorted(SUITES))}")
        return False
    names = [n for n in SUITES if (n in only if only else n in STATIC or not static)]
    test_tools()
    # Taken out: a suite that starts `drift test` itself decides for itself.
    again_here = os.environ.pop("DRIFT_TEST_AGAIN", None)
    # Started with `&` from a script Ctrl+C is ignored, and so by every program a suite starts; some
    # are stopped with that signal (the recorder).
    if signal.getsignal(signal.SIGINT) == signal.SIG_IGN:
        signal.signal(signal.SIGINT, signal.default_int_handler)
    with test_slot():
        # Alone and first: lint's own "ok" lines depend on the shared fail count.
        if not only or "lint" in only:
            lint()
        before = common.fails
        failed = run_parallel(names)
        # Side by side on a small or busy machine a suite can miss its time. The gates
        # (test_in_clean_copy) do this themselves, in flaky.log; the daily run asks for it here.
        if failed and full and (again_here or not in_clean_copy()):
            print(f"\n{' '.join(failed)} failed; once more, alone (a check that passes now was a timing flake)", flush=True)
            first, common.fails = common.fails, before
            again = [n for n in failed if run_parallel([n])]
            if again:
                common.fails = first
            else:
                report("WARN", f"flaky: {' '.join(failed)} failed beside the other suites and passed alone")
            failed = again
    took = sorted(((SECONDS[n], n) for n in names if n in SECONDS), reverse=True)
    if took:
        print("\ntime per suite: " + ", ".join(f"{n} {s:.0f} s" for s, n in took))
    if failed:
        print(f"\nrun again while fixing: drift test {' '.join(failed)}")
    elif full and tree and common.fails == 0:
        mark_passed(tree)
    return True


# The daily run: GitHub's scheduled run needs paid minutes, so the machine that develops
# Drift tests `origin/main` itself, once a day, in a clean copy (a file never added fails there).
# Off unless switched on (`drift test --daily on`: the timer); `drift test --fresh` is the same run
# by hand. Its result is kept for `drift test --last`, `drift doctor` and Settings → Updates; a
# passing run also writes the stamp (`PASSED`), so after `drift update` doctor knows that code.
DAILY = DRIFT_STATE / "daily-test.json"
DAILY_LOG = DRIFT_STATE / "daily-test.log"
DAILY_TIMER = "drift-daily-test.timer"
DAILY_GAP = 20 * 3600   # the timer asks every hour; one run a day at most
# Not the session's display: the five window compile checks get their own headless sway, as
# in every run. Nothing reaches the desktop.
FRESH_ENV = {"QT_QPA_PLATFORM": "offscreen", "DRIFT_TEST_AGAIN": "1"}
FRESH_DROP = ("WAYLAND_DISPLAY", "DISPLAY", "HYPRLAND_INSTANCE_SIGNATURE", "DRIFT_REPO", "DRIFT_HOME")


# A push to main asks for the daily run now (`drift test --daily soon`, the pre-push hook): the
# commit main is about to hold. The run takes the note away when it starts; one it could not take
# (battery, a game in fullscreen) is there for the next hour's timer.
PUSHED = DRIFT_STATE / "main-pushed"
PUSH_WAIT = 120  # s for the push to arrive: the hook runs before it


def daily_soon(sha):
    """Nobody waits for the full run of what was pushed to main: the daily run's service does it in the
    background, on a machine that has the daily run on."""
    if not daily_on():
        return
    write_atomic(PUSHED, sha + "\n")
    subprocess.run(["systemctl", "--user", "start", "--no-block", DAILY_TIMER.replace(".timer", ".service")], capture_output=True)
    print("the full run on main follows in the background (`drift test --last` shows it)")


def pushed():
    try:
        return PUSHED.read_text().strip()
    except OSError:
        return ""


def fetch_main(want=""):
    """`git fetch origin main`; with `want`, again until main holds that commit or PUSH_WAIT is over."""
    end = time.monotonic() + PUSH_WAIT
    while True:
        ok = subprocess.run(["git", "fetch", "--quiet", "origin", "main"], cwd=TESTS.parent, env=git_env(),
                            stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=180).returncode == 0
        if not want or git_out("merge-base", "--is-ancestor", want, "origin/main") is not None or time.monotonic() > end:
            return ok
        time.sleep(3)


def daily_state(path=None):
    try:
        state = json.loads((path or DAILY).read_text())
        return state if isinstance(state, dict) else {}
    except (OSError, ValueError):
        return {}


def write_daily(state, path=None):
    path = path or DAILY
    write_atomic(path, json.dumps(state, indent=1) + "\n")


def failed_suites(out):
    """The suites a `drift test` output names as failed ("run again while fixing: drift test a b"),
    or its first FAIL lines when no suite failed (lint, a clean copy that could not be made)."""
    m = re.search(r"^run again while fixing: drift test (.+)$", out, re.M)
    if m:
        return m.group(1).split()
    return [l[6:].strip()[:160] for l in out.splitlines() if l.startswith("FAIL  ")][:3]


def notify(title, body):
    """A normal notification (the user's notification daemon), never a window, with Drift's icon (the
    title says passed or failed). Quiet when none runs."""
    try:
        subprocess.run(notify_args(title, body, icon="drift"), capture_output=True, timeout=10)
    except (OSError, subprocess.TimeoutExpired):
        pass


def busy():
    """A fullscreen window has the focus (a game): the scheduled run waits for the next hour."""
    try:
        r = subprocess.run(["hyprctl", "-j", "activewindow"], capture_output=True, text=True, timeout=5)
        window = json.loads(r.stdout or "{}")
        return isinstance(window, dict) and bool(window.get("fullscreen"))
    except (OSError, ValueError, subprocess.TimeoutExpired):
        return False


def fresh_env():
    env = {k: v for k, v in git_env().items() if k not in FRESH_DROP}
    env.update(FRESH_ENV)
    env["DRIFT_CLEAN_COPY"] = "1"
    return env


def run_logged(cmd, cwd, env, log, on_line=None):
    """Run `cmd`, its output to `log` and to `on_line` (default: the terminal, unless quiet);
    (exit code, output)."""
    lines = []
    with open(log, "w") as f, subprocess.Popen(cmd, cwd=cwd, env=env, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                                               stderr=subprocess.STDOUT, text=True) as p:
        for line in p.stdout:
            f.write(line)
            f.flush()
            lines.append(line)
            if on_line:
                on_line(line)
            elif not common.quiet:
                print(line, end="", flush=True)
        return p.wait(), "".join(lines)


def fresh(force=False, scheduled=False, now=None):
    """`drift test --fresh` (and, scheduled, the daily timer): `origin/main`, fetched now, tested in a
    clean copy with the full `drift test`. Skipped when main's code is the one the last run tested
    (pass or fail) unless force; scheduled, also within DAILY_GAP of the last run (not after a push to main)
    and while a fullscreen window has the focus. Notifies when a run fails, and once when it passes again.
    Holds the update lock: not while an update runs, and no update while it tests."""
    from .update import Busy, busy_text, update_lock
    try:
        with update_lock("drift test --daily run" if scheduled else "drift test --fresh"):
            return fresh_locked(force, scheduled, now)
    except Busy as b:
        if scheduled:
            print(f"daily run: {busy_text(b)}: next hour")
        else:
            report("FAIL", f"drift test --fresh: {busy_text(b)}")
        return True


def fresh_locked(force=False, scheduled=False, now=None):
    now = now or time.time()
    last = daily_state()
    want = pushed() if scheduled else ""
    if scheduled and not want and now - last.get("time", 0) < DAILY_GAP:
        print(f"daily run: the last one was {(now - last['time']) / 3600:.0f} h ago: next one later")
        return True
    if scheduled and busy():
        print("daily run: a fullscreen window has the focus: next hour")
        return True
    fetched = fetch_main(want)
    if want and pushed() == want:
        PUSHED.unlink()
    if not fetched:
        print("daily run: `git fetch origin` failed: testing origin/main as fetched last")
    sha = git_out("rev-parse", "--verify", "-q", "origin/main^{commit}")
    if not sha:
        report("FAIL", "daily run: no origin/main in the repo")
        return True
    tree = git_out("rev-parse", f"{sha}^{{tree}}")
    if not force and tree == last.get("tree"):
        print(f"daily run: main's code ({tree[:10]}) is the one the last run tested "
              f"({'passed' if last.get('passed') else 'failed'}): skipped (`drift test --fresh --force` runs it)")
        if scheduled:
            write_daily({**last, "checked": int(now)})
        return True
    print(f"daily run: origin/main {sha[:10]} in a clean copy (log: {DAILY_LOG})", flush=True)
    state = test_commit(sha, tree, fetched=fetched, now=now, showcase=True)
    if state["passed"]:
        report("ok", f"daily run: main {sha[:10]} passed")
    else:
        report("FAIL", f"daily run: main {sha[:10]} failed: {', '.join(state['failed']) or 'see the log'} (log: {DAILY_LOG})")
    return True


SHOWCASE_LOG = DRIFT_STATE / "daily-showcase.log"


def showcase_checks(copy, on_line=None):
    """`tests/showcase/make.sh --check` of the clean copy: the checks that click across
    monitors in a nested Hyprland, which no headless suite can. It opens in a headless sway of its
    own, so it needs no desktop and gets none. {"skipped": why} without its programs, else {"passed", "checks": {name: "ok" or why}}."""
    script = copy / "tests/showcase/make.sh"
    if not script.is_file():
        return {"skipped": "no tests/showcase/make.sh"}
    env = {k: v for k, v in git_env().items() if k not in ("DRIFT_REPO", "DRIFT_HOME", "WAYLAND_DISPLAY", "DISPLAY")}
    code, out = run_logged(["sh", str(script), "--check"], copy, env, SHOWCASE_LOG, on_line)
    missing = re.search(r"^showcase: missing:(.*)$", out, re.M)
    if missing:
        return {"skipped": "missing" + missing.group(1)}

    def results(out):
        return {m.group(1): ("ok" if m.group(2) == "ok" else m.group(2)[:160]) for m in re.finditer(r"^check (\S+): (ok|FAIL.*)$", out, re.M)}
    checks = results(out)
    failed = [n for n, v in checks.items() if v != "ok"]
    # They click and look after fixed waits: the same second chance, alone, as a suite gets.
    if code and failed:
        code, out = run_logged(["sh", str(script), "--check", *failed], copy, env, SHOWCASE_LOG, on_line)
        again = results(out)
        for n in failed:
            if again.get(n) == "ok":
                report("WARN", f"flaky: showcase {n}: {checks[n]} (passed when run again alone)")
        checks.update(again)
    return {"passed": code == 0 and bool(checks) and all(v == "ok" for v in checks.values()), "checks": checks,
            "log": str(SHOWCASE_LOG)}


def test_commit(sha, tree, fetched=True, now=None, repo=None, on_line=None, showcase=False):
    """The full `drift test` of `sha` in a clean copy (from `repo`, default this checkout), the
    daily run's record and, green, the stamp; notifies when it fails, and once when it passes again.
    `drift test --fresh` and `drift update --test` (`on_line` gets the output) both run it."""
    now = now or time.time()
    last = daily_state()
    DAILY_LOG.parent.mkdir(parents=True, exist_ok=True)
    try:
        with clean_copy(sha, repo) as copy:
            code, out = run_logged([sys.executable, str(copy / "bin/drift"), "test", "--force"], copy, fresh_env(), DAILY_LOG,
                                   on_line)
            # The showcase checks after a green run only: a red one is red already.
            shown = showcase_checks(copy, on_line) if showcase and code == 0 else None
    except RuntimeError as e:
        code, out, shown = 1, f"FAIL  no clean copy: {e}\n", None
        DAILY_LOG.write_text(out)
    failed = [] if code == 0 else failed_suites(out)
    if shown and shown.get("passed") is False:
        failed += [f"showcase {n}" for n, v in shown["checks"].items() if v != "ok"] or ["showcase checks"]
    passed = not failed and code == 0
    state = {"time": int(now), "checked": int(now), "commit": sha, "tree": tree, "passed": passed,
             "failed": failed, "log": str(DAILY_LOG), "fetched": fetched}
    if shown is not None:
        state["showcase"] = shown
    write_daily(state)
    if passed:
        # The clean copy's own run wrote the stamp already; again here in case it was an older drift.
        mark_passed(tree, clean=True)
        if last and not last.get("passed", True):
            notify("Drift: the daily test passes again", f"main {sha[:10]}")
    else:
        if code == 0:
            # The suites passed, a showcase check did not: the stamp the copy wrote goes.
            unmark_passed(tree)
        what = ", ".join(state["failed"]) or "see the log"
        notify("Drift: the daily test failed", f"main {sha[:10]}: {what}\nLog: {DAILY_LOG}")
    return state


def daily_line(state=None, now=None):
    """(level, text) for `drift doctor` and `drift test --last`, None when no run is recorded."""
    state = daily_state() if state is None else state
    if not state.get("commit"):
        return None
    when = time.strftime("%Y-%m-%d %H:%M", time.localtime(state["time"]))
    shown = state.get("showcase")
    if shown is not None:
        when += "; showcase checks: " + (f"skipped: {shown['skipped']}" if "skipped" in shown else
                                         f"{sum(v == 'ok' for v in shown.get('checks', {}).values())} of {len(shown.get('checks', {}))} ok")
    if state.get("passed"):
        return "ok", f"daily run: main {state['commit'][:10]} passed ({when})"
    what = ", ".join(state.get("failed") or []) or "see the log"
    return "WARN", f"daily run: main {state['commit'][:10]} failed ({when}): {what} (log: {state.get('log', DAILY_LOG)})"


def daily_on():
    code = subprocess.run(["systemctl", "--user", "is-enabled", "--quiet", DAILY_TIMER], capture_output=True).returncode
    return code == 0


def daily_switch(on):
    """`drift test --daily on|off`: the timer of the daily run, on this machine only."""
    link = UNITS / DAILY_TIMER
    if on and not link.exists():
        report("FAIL", f"{DAILY_TIMER} is not installed (`drift install` links it)")
        return
    code, out = common.run(["systemctl", "--user", "enable" if on else "disable", "--now", DAILY_TIMER])
    if not on and not link.is_symlink() and (SYSTEMD / DAILY_TIMER).is_file():
        # systemd removes a unit linked from outside its folders on disable; the install link stays.
        os.symlink(SYSTEMD / DAILY_TIMER, link)
    if code:
        report("FAIL", f"systemctl --user {'enable' if on else 'disable'} --now {DAILY_TIMER}: {out.strip()[:200]}")
    elif on:
        report("ok", "daily run on: once a day, on mains power, `origin/main` in a clean copy (`drift test --last`)")
    else:
        report("ok", "daily run off")


def last(json_mode=False):
    """`drift test --last`: the last daily (or --fresh) run. --json: {run: the recorded state (commit,
    time, passed, failed, log, showcase) or null, level, text, timer}."""
    line = daily_line()
    if json_mode:
        state = daily_state()
        print(json.dumps({"run": state if state.get("commit") else None, "level": line[0] if line else None,
                          "text": line[1] if line else "no daily run yet", "timer": daily_on()}))
        return
    print(line[1] if line else "no daily run yet (`drift test --fresh`, or `drift test --daily on`)")
    for name, result in (daily_state().get("showcase") or {}).get("checks", {}).items():
        print(f"  showcase {name}: {result}")
    print("timer: " + ("on" if daily_on() else "off (`drift test --daily on`)"))
