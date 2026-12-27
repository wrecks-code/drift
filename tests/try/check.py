#!/usr/bin/python3
"""`drift test try` (run_try in bin/drift_lib/testing.py): the whole of `drift try` on a headless
compositor, nothing on the desktop.

    check.py <wayland socket of the headless sway> <a made-up home with a file or two in it>

It starts `drift try` three times: once to look (the surfaces answer, mouse and keyboard work through
the window, the sandbox holds, the home and the user's services are as before) and to close the window,
once to kill it hard, once with Ctrl+C and --keep. DRIFT_SHOT=<folder>: pictures of the first."""
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import time
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
sys.dont_write_bytecode = True
sys.path.insert(0, str(REPO / "bin"))
from drift_lib import trying  # noqa: E402
from hand import ALT, CTRL, ESCAPE, J, RIGHT, SPACE, SUPER, Hand  # noqa: E402

SOCK, HOME = sys.argv[1], Path(sys.argv[2])
SCREEN = (1920, 1200)
SURFACES = ("bar", "dock", "launcher", "notifications", "osd", "overview", "switcher", "desktop", "power", "clipboard")
SHOTS = os.environ.get("DRIFT_SHOT")
passed, failed = [], []


def check(name, ok, info=""):
    (passed if ok else failed).append(name)
    if not ok:
        print(f"DRIFT-TEST FAIL {name}: {str(info)[:600]}", flush=True)
    return ok


def wait_for(condition, seconds=20):
    until = time.monotonic() + seconds
    while time.monotonic() < until:
        found = condition()
        if found:
            return found
        time.sleep(0.05)
    return None


def children(pid):
    try:
        return [int(p) for p in Path(f"/proc/{pid}/task/{pid}/children").read_text().split()]
    except OSError:
        return []


def sway(*command):
    ipc = next(Path(SOCK).parent.glob("sway-ipc.*.sock"))
    return subprocess.run(["swaymsg", "-s", str(ipc), *command], capture_output=True, text=True).stdout


def window():
    """The rectangle of the one window on the headless desktop, None without one."""
    def find(node):
        if node.get("app_id"):
            yield node["rect"]
        for n in node.get("nodes", []) + node.get("floating_nodes", []):
            yield from find(n)
    return next(find(json.loads(sway("-t", "get_tree"))), None)


class Try:
    """One `drift try` on the headless desktop."""

    def __init__(self, *args):
        self.log = HOME.parent / f"try-{len(passed) + len(failed)}.log"
        env = {**os.environ, "HOME": str(HOME), "WAYLAND_DISPLAY": SOCK}
        with open(self.log, "w") as out:
            self.proc = subprocess.Popen([sys.executable, str(REPO / "bin/drift"), "try", *args], env=env, stdin=subprocess.DEVNULL,
                                         stdout=out, stderr=subprocess.STDOUT, start_new_session=True)
        self.up = wait_for(lambda: "  End   " in self.said() or self.proc.poll() is not None, 90) and self.proc.poll() is None
        # bwrap, its first process in there, and what that one runs.
        self.first = next((c for b in children(self.proc.pid) for c in children(b)), None)
        self.session = None

    def said(self):
        return self.log.read_text(errors="replace")

    def inside(self, *command, timeout=20):
        """A command in the sandbox with the environment the bar has; its output."""
        if self.session is None:
            for pid in Path("/proc").glob("[0-9]*"):
                try:
                    same = os.readlink(pid / "ns/pid") == os.readlink(f"/proc/{self.first}/ns/pid")
                    if same and (pid / "cmdline").read_bytes() == b"qs\0-c\0bar\0":
                        self.session = [e.decode() for e in (pid / "environ").read_bytes().split(b"\0") if e]
                except OSError:
                    continue
        argv = ["nsenter", "-t", str(self.first), "-U", "-m", "-p", "-i", "--preserve-credentials", "env", "-i", *(self.session or []), *command]
        try:
            return subprocess.run(argv, capture_output=True, text=True, timeout=timeout).stdout
        except subprocess.TimeoutExpired:
            return ""

    def state(self, surface):
        try:
            return json.loads(self.inside("qs", "-c", surface, "ipc", "call", surface, "state"))
        except ValueError:
            return {}

    def layer(self, name):
        return f'"{name}"' in self.inside("hyprctl", "layers", "-j")

    def over(self, seconds=15):
        """Ended, with every process that was in there."""
        return wait_for(lambda: self.proc.poll() is not None and not trying.alive(self.first), seconds)


def host():
    """What must be the same afterwards: the made-up home, and the running user services if there are any."""
    tree = {str(p.relative_to(HOME)): (p.lstat().st_mtime_ns, p.lstat().st_size) for p in sorted(HOME.rglob("*"))}
    session = subprocess.run(["systemctl", "--user", "show-environment"], capture_output=True, text=True).stdout
    units = subprocess.run(["systemctl", "--user", "show", "-p", "Id,InvocationID", "graphical-session.target", "drift-session.target",
                            *[f"drift-{s}.service" for s in SURFACES]], capture_output=True, text=True).stdout
    kept = [l for l in session.splitlines() if l.startswith(("WAYLAND_DISPLAY=", "DISPLAY=", "HYPRLAND_", "XDG_", "PATH="))]
    return {"home": tree, "user manager": kept, "units": units}


def shot(name):
    if SHOTS:
        rect = window()
        time.sleep(0.8)
        subprocess.run(["grim", "-g", f"{rect['x']},{rect['y']} {rect['width']}x{rect['height']}", f"{SHOTS}/{name}.png"],
                       env={**os.environ, "WAYLAND_DISPLAY": SOCK})


def look(hand):
    t = Try()
    if not check("it comes up", t.up, t.said()):
        return t
    text = t.said()
    check("the terminal names three things and the way out", all(w in text for w in ("clock", "launcher", "wallpaper", "Ctrl+C", "Ctrl+Alt")), text)

    rect, monitors = {}, []

    def one_output():
        nonlocal rect, monitors
        rect, monitors = window() or {}, json.loads(t.inside("hyprctl", "monitors", "-j") or "[]")
        size = (rect.get("width"), rect.get("height"))
        return [(m["name"], m["width"], m["height"]) for m in monitors] == [("WAYLAND-1", *size)] and size == trying.WINDOW
    check("one output, the window", wait_for(one_output), (rect, monitors))
    check("no config error", not t.inside("hyprctl", "configerrors").strip(), t.inside("hyprctl", "configerrors"))
    for s in SURFACES:
        check(f"{s} answers", wait_for(lambda: t.state(s).get("target") == s), t.inside("cat", f"{HOME}/.local/state/drift/try/drift-{s}.log"))
    check("the wallpaper is there", wait_for(lambda: "Dusk.png" in t.inside("awww", "query") if shutil.which("awww") else True), t.inside("awww", "query"))
    check("the desktop's keys", "German" in t.inside("hyprctl", "devices"), t.inside("hyprctl", "devices"))
    shot("1-desktop")

    # Through the window, as a hand would.
    x, y = rect["x"], rect["y"]
    middle = (x + rect["width"] // 2, y + rect["height"] // 2)
    hand.click(middle[0], y + 34)
    check("a click on the clock opens its popout", wait_for(lambda: t.layer("drift-bar-popout")), t.inside("hyprctl", "layers"))
    shot("2-clock")
    hand.keys(ESCAPE)
    wait_for(lambda: not t.layer("drift-bar-popout"))
    # Held: Hyprland fires a key's shortcut again when it is let go, which must not close it.
    hand.keys(CTRL, ALT, SPACE, hold=0.5)
    check("Ctrl+Alt+Space opens the launcher, held or not", wait_for(lambda: t.state("launcher").get("shown")), t.state("launcher"))
    shot("3-launcher")
    hand.keys(ESCAPE)
    wait_for(lambda: not t.state("launcher").get("shown"))
    hand.keys(SUPER)
    check("a tap of Super opens the launcher", wait_for(lambda: t.state("launcher").get("shown")), t.state("launcher"))
    hand.keys(SUPER, hold=1)
    check("the next one closes it, held or not", wait_for(lambda: not t.state("launcher").get("shown")), t.state("launcher"))
    # A key for it from Settings → Keys, a second long.
    t.inside(sys.executable, "-c", "import json, sys; f = sys.argv[1]; d = json.load(open(f)); "
             "d['driftKeys'] = {'binds': [{'key': 'CTRL + ALT + J', 'action': 'launcher'}]}; json.dump(d, open(f, 'w'))",
             f"{HOME}/.config/drift/settings.json")
    t.inside("drift", "apply")
    t.inside("hyprctl", "reload")
    # Drift's Super+J (64) comes a moment after the reload; its stand-in Ctrl+Alt+J (12) must not join yours.
    def on_j(mask):
        return [b["description"] for b in json.loads(t.inside("hyprctl", "binds", "-j") or "[]") if b["key"] == "J" and b["modmask"] == mask]
    wait_for(lambda: on_j(64))
    check("a key set for the launcher is bound, and alone on its key", on_j(12) == ["launcher"] and on_j(64), (on_j(12), on_j(64)))
    hand.keys(CTRL, ALT, J, hold=1)
    check("held for a second it opens the launcher and leaves it open", t.state("launcher").get("shown"), t.state("launcher"))
    hand.keys(CTRL, ALT, J, hold=1)
    check("the second press closes it", not t.state("launcher").get("shown"), t.state("launcher"))
    hand.click(*middle, RIGHT)
    check("a right click opens the desktop's menu", wait_for(lambda: t.state("desktop").get("shown")), t.state("desktop"))
    shot("4-menu")
    hand.keys(ESCAPE)
    wait_for(lambda: not t.state("desktop").get("shown"))

    # What would act on the computer says so and does nothing.
    t.inside("systemctl", "poweroff")
    check("power actions are left out, with a notification", wait_for(lambda: t.layer("drift-notifications")), t.inside("hyprctl", "layers"))
    shot("5-left-out")
    t.inside("drift", "settings", "windows", "gaps")
    check("the settings open at the row asked for", wait_for(lambda: (t.state("settings").get("page"), t.state("settings").get("row")) == ("driftHypr", "Gaps between windows")), t.inside("cat", f"{HOME}/.local/state/drift/try/drift-settings.log"))
    shot("6-settings")
    t.inside("hyprctl", "dispatch", 'hl.dsp.global("driftoverview:toggle-WAYLAND-1")')
    check("the overview opens over it", wait_for(lambda: t.state("overview").get("shown")), t.state("overview"))
    shot("7-overview")

    found = json.loads(t.inside(sys.executable, str(REPO / "tests/try/inside.py"), str(REPO), str(HOME), str(Path.home())) or "{}")
    for key, name in (("reached", "none of the desktop's sockets and devices is there"), ("answered", "no service of the computer answers"),
                      ("written", "the system and the checkout take no write"), ("disks", "no disk is writable"), ("marker", "the home is not the user's")):
        check(name, found.get(key) == [], found.get(key))
    check("no process from outside", "systemd" not in found.get("processes", ["systemd"]), found.get("processes"))
    env = found.get("env", {})
    check("the desktop's connection is Hyprland's alone", env and "WAYLAND_SOCKET" not in env and env.get("WAYLAND_DISPLAY") != SOCK, env)
    errors = t.inside("sh", "-c", f"cat {HOME}/.local/state/drift/try/drift-*.log")
    bad = [l for l in errors.splitlines() if re.search(r"TypeError|ReferenceError|is not defined|Traceback|is not a type", l)]
    check("no surface logs an error of its code", not bad, bad[:4])
    return t


def main():
    if not any(Path("/dev/dri").glob("renderD*")):
        print("DRIFT-TEST SKIP no graphics card here, which a nested Hyprland needs")
        return
    problems, _ = trying.programs_missing()
    why = [what for what, _ in problems] or [w for w in [trying.sandbox_refused()] if w]
    if why:
        print("DRIFT-TEST SKIP " + "; ".join(why))
        return
    before = host()
    hand = Hand(SOCK, *SCREEN)
    t = look(hand)
    if t.up:
        sway("[app_id=.*]", "kill")
        check("closing the window ends it", t.over() and t.proc.returncode == 0, t.said())
    t = Try()
    os.killpg(t.proc.pid, signal.SIGKILL)
    check("killed hard, nothing is left", t.up and t.over(), t.said())
    t = Try("--keep")
    t.proc.send_signal(signal.SIGINT)
    check("Ctrl+C ends it", t.up and t.over() and t.proc.returncode == 0, t.said())
    kept = re.search(r"Kept: (\S+)", t.said())
    check("--keep leaves the home it ran with", kept and (Path(kept[1]) / ".config/drift/settings.json").is_file(), t.said())
    if kept:
        shutil.rmtree(kept[1], ignore_errors=True)
    after = host()
    for what in before:
        check(f"as before: {what}", before[what] == after[what], [x for x in after[what] if x not in before[what]] if what != "units" else after[what])
    print(f"DRIFT-TEST RESULT pass={len(passed)} fail={len(failed)}", flush=True)


main()
