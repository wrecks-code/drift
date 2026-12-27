"""drift-wallpaper shows the picture on an output that appears after the first `awww img`
(a dock, MST): at once on Hyprland's monitoradded event, and at the latest at the loop's next
wake, which logs what it repaired. A new version of the script on disk ends the service.
A stand-in awww keeps what each output shows; the event socket is a Unix socket here.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import json
import os
import shutil
import socket
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path
from unittest import mock

SCRIPT = Path(__file__).parents[2] / "bin" / "drift-wallpaper"  # bin/drift_lib is beside it

# `query` logs "query" in $STATE/queries, lists the outputs in $STATE/outputs, each with what it shows
# (default: black), and then, while $STATE/hold exists and $STATE/go does not, writes $STATE/querying and
# waits for $STATE/go (a busy machine, held as long as the test needs);
# `img [--outputs a,b] [--resize r] -- path` sets it on those (all by default) and logs the call (and
# the --resize value in $STATE/resize.<output>); with $STATE/img-fails it changes nothing and exits 3.
FAKE_AWWW = """#!/bin/sh
S="$STATE"
case "$1" in
query)
	while read -r o; do
		v=$(cat "$S/shows.$o" 2>/dev/null)  # read once: a test may remove it meanwhile
		if [ -n "$v" ]; then echo ": $o: 100x100, scale: 1, currently displaying: image: $v"
		else echo ": $o: 100x100, scale: 1, currently displaying: color: 000000"; fi
	done <"$S/outputs"
	echo query >>"$S/queries"
	if [ -e "$S/hold" ] && [ ! -e "$S/go" ]; then
		: >"$S/querying"
		while [ ! -e "$S/go" ]; do sleep 0.05; done
	fi ;;
img)
	shift; only="" resize=""
	while [ "$1" != -- ]; do
		case "$1" in --outputs) only=$2; shift ;; --resize) resize=$2; shift ;; esac
		shift
	done
	shift
	echo "img ${only:-all} $1" >>"$S/calls"
	if [ -e "$S/img-fails" ]; then exit 3; fi
	for o in $(cat "$S/outputs"); do
		case ",${only:-$o}," in *",$o,"*) echo "$1" >"$S/shows.$o"; echo "$resize" >"$S/resize.$o" ;; esac
	done ;;
esac
"""

# `-j monitors` prints $STATE/monitors.json (Hyprland's list); without it, it fails as hyprctl does
# without Hyprland.
FAKE_HYPRCTL = """#!/bin/sh
exec cat "$STATE/monitors.json"
"""


class Wallpaper(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="drift-wp-")
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.state = self.root / "state"
        self.state.mkdir()
        (self.state / "outputs").write_text("eDP-1\n")
        awww = self.root / "awww"
        awww.write_text(FAKE_AWWW)
        awww.chmod(0o755)
        hyprctl = self.root / "hyprctl"
        hyprctl.write_text(FAKE_HYPRCTL)
        hyprctl.chmod(0o755)
        daemon = self.root / "awww-daemon"
        daemon.write_text("#!/bin/sh\nexec sleep 600\n")
        daemon.chmod(0o755)
        self.pic = self.root / "a.png"
        self.pic.touch()
        self.session = self.root / "drift" / "session.json"
        self.session.parent.mkdir()
        self.session.write_text(json.dumps({"wallpaperPath": str(self.pic)}))
        # drift · Wallpaper's settings: none set, unless a test writes some.
        self.settings = self.root / "config" / "settings.json"
        # The Hyprland event socket, at $XDG_RUNTIME_DIR/hypr/<signature>/.socket2.sock
        sockdir = self.root / "run" / "hypr" / "sig"
        sockdir.mkdir(parents=True)
        self.server = socket.socket(socket.AF_UNIX)
        self.server.bind(str(sockdir / ".socket2.sock"))
        self.server.listen(1)
        self.addCleanup(self.server.close)
        # A copy, so a test can put a new version in its place.
        self.script = self.root / "drift-wallpaper"
        shutil.copy2(SCRIPT, self.script)
        self.log = self.root / "log"
        env = dict(os.environ, AWWW=str(awww), STATE=str(self.state), DRIFT_WALLPAPER_SESSION=str(self.session), DRIFT_REPO=str(SCRIPT.parents[1]),
                   DRIFT_WALLPAPER_SETTINGS=str(self.settings), HYPRCTL=str(hyprctl),
                   XDG_RUNTIME_DIR=str(self.root / "run"), HYPRLAND_INSTANCE_SIGNATURE="sig", DRIFT_WALLPAPER_SETTLE="0.1",
                   # The online source's cache, and a Wallhaven nobody answers at (no real network in tests).
                   XDG_CACHE_HOME=str(self.root / "cache"), DRIFT_WALLHAVEN_URL="http://127.0.0.1:9/api/v1/search")
        with self.log.open("w") as log:
            self.proc = subprocess.Popen([str(self.script)], env=env, stdout=log, stderr=subprocess.STDOUT, start_new_session=True)
        self.addCleanup(self.stop)

    def stop(self):
        if self.proc.poll() is None:
            self.proc.terminate()
        self.proc.wait(10)

    def poke(self):
        """A change in the state folder: one wake of the loop (the 60 s timer is the other)."""
        (self.session.parent / "poke").write_text("")

    def add_output(self, name):
        with (self.state / "outputs").open("a") as f:
            f.write(f"{name}\n")

    def wait_log(self, text, times=1, secs=6):
        end = time.time() + secs
        while time.time() < end:
            if self.log.read_text().count(text) >= times:
                return True
            time.sleep(0.1)
        return False

    def shows(self, output):
        f = self.state / f"shows.{output}"
        return f.read_text().strip() if f.exists() else ""

    def wait_for(self, output, secs=6):
        end = time.time() + secs
        while time.time() < end:
            if self.shows(output) == str(self.pic):
                return True
            time.sleep(0.1)
        return False

    def test_output_added_later_gets_the_picture_on_the_event(self):
        self.assertTrue(self.wait_for("eDP-1"), "first picture")
        conn, _ = self.server.accept()
        self.addCleanup(conn.close)
        with (self.state / "outputs").open("a") as f:
            f.write("DP-4\n")
        conn.sendall(b"monitoradded>>2\nmonitoraddedv2>>2,DP-4,desc\n")
        self.assertTrue(self.wait_for("DP-4"), "new output shows the picture")
        calls = (self.state / "calls").read_text().splitlines()
        self.assertEqual(calls[0], f"img all {self.pic}")
        self.assertIn(f"img DP-4 {self.pic}", calls)
        self.assertNotIn(f"img eDP-1 {self.pic}", calls)
        self.assertEqual(json.loads(self.session.read_text()), {"wallpaperPath": str(self.pic)})

    def test_output_without_the_picture_is_filled_without_an_event(self):
        self.assertTrue(self.wait_for("eDP-1"), "first picture")
        with (self.state / "outputs").open("a") as f:
            f.write("DP-6\n")
        # Any wake of the loop will do; a change in the state folder is one (the 60 s timer is the other).
        (self.session.parent / "poke").write_text("")
        self.assertTrue(self.wait_for("DP-6"), "black output gets the picture")

    def test_output_black_again_after_dpms_is_repaired_and_logged(self):
        # After the screens were off, an MST monitor came back as a new output; awww showed
        # `color: 000000` there and no monitoradded reached the loop. The next wake repairs and logs it.
        self.assertTrue(self.wait_for("eDP-1"), "first picture")
        self.add_output("DP-9")
        self.poke()
        self.assertTrue(self.wait_for("DP-9"), "second monitor shows the picture")
        (self.state / "shows.DP-9").unlink()
        self.poke()
        self.assertTrue(self.wait_for("DP-9"), "black again: the picture again")
        line = "safety net: DP-9 (color: 000000) instead of the picture; awww img --outputs DP-9: exit 0"
        self.assertTrue(self.wait_log(line, times=2), self.log.read_text())
        self.assertNotIn("eDP-1", self.log.read_text(), "an output with the picture is not touched")

    def test_failed_repair_is_logged_with_its_exit_code(self):
        self.assertTrue(self.wait_for("eDP-1"), "first picture")
        (self.state / "img-fails").touch()
        self.add_output("DP-6")
        self.poke()
        line = "safety net: DP-6 (color: 000000) instead of the picture; awww img --outputs DP-6: exit 3"
        self.assertTrue(self.wait_log(line), self.log.read_text())

    def test_new_version_on_disk_ends_the_service(self):
        # The service ran the loop it read before the safety net was merged, for hours.
        self.assertTrue(self.wait_for("eDP-1"), "first picture")
        new = self.root / "drift-wallpaper.new"
        shutil.copy2(SCRIPT, new)
        os.replace(new, self.script)  # as git writes it: a new file in its place
        self.poke()
        self.assertEqual(self.proc.wait(10), 75, self.log.read_text())
        self.assertIn("drift-wallpaper changed on disk", self.log.read_text())

    def queries(self):
        f = self.state / "queries"
        return len(f.read_text().splitlines()) if f.exists() else 0

    def a_full_pass(self):
        """Waits until the loop has run a whole pass that began after now: a poke and its `awww query`
        three times (the first may belong to a pass that read the state before now, the second
        starts the pass that reads it, the third shows that one ended)."""
        for _ in range(3):
            n = self.queries()
            self.poke()
            self.assertTrue(self.wait_until(lambda: self.queries() > n), "the loop does not wake")

    def test_change_while_the_loop_is_busy_is_not_lost(self):
        # The poke lands after `awww query` read the outputs and before the loop waits again: it must
        # still wake the loop (it used to wait for the 60 s timer; red on the Ubuntu runner).
        self.assertTrue(self.wait_for("eDP-1"), "first picture")
        (self.state / "hold").touch()
        self.poke()
        self.assertTrue(self.wait_until(lambda: (self.state / "querying").exists()), "the loop is inside a query")
        self.add_output("DP-6")
        self.poke()
        (self.state / "go").touch()
        self.assertTrue(self.wait_for("DP-6"), "black output gets the picture")

    def resize(self, output):
        f = self.state / f"resize.{output}"
        return f.read_text().strip() if f.exists() else ""

    def set_settings(self, **values):
        self.settings.parent.mkdir(exist_ok=True)
        tmp = self.settings.with_name("settings.json.tmp")
        tmp.write_text(json.dumps({"$version": 1, "driftWallpaper": values}))
        os.replace(tmp, self.settings)

    def wait_until(self, check, secs=6):
        end = time.time() + secs
        while time.time() < end:
            if check():
                return True
            time.sleep(0.1)
        return False

    def test_fit_fills_by_default_and_follows_the_setting(self):
        self.assertTrue(self.wait_for("eDP-1"), "first picture")
        self.assertTrue(self.wait_until(lambda: self.resize("eDP-1") == "crop"), (self.state / "calls").read_text())
        self.set_settings(fit="fit")
        self.assertTrue(self.wait_until(lambda: self.resize("eDP-1") == "fit"), (self.state / "calls").read_text())
        self.set_settings(fit="centre")
        self.assertTrue(self.wait_until(lambda: self.resize("eDP-1") == "no"), (self.state / "calls").read_text())
        # A monitor that comes later gets the same fit.
        self.add_output("DP-6")
        self.poke()
        self.assertTrue(self.wait_for("DP-6"))
        self.assertTrue(self.wait_until(lambda: self.resize("DP-6") == "no"), (self.state / "calls").read_text())


    def test_online_source_is_topped_up_at_a_wake_and_offline_changes_nothing(self):
        # The loop runs drift-wallpaper-source fill; without network it logs one line, the picture stays.
        self.assertTrue(self.wait_for("eDP-1"), "first picture")
        self.set_settings(source="wallhaven")
        self.assertTrue(self.wait_log("drift-wallpaper-source: wallhaven search failed"), self.log.read_text())
        self.assertTrue((self.root / "cache" / "drift" / "wallpapers" / "wallhaven" / "pool").is_dir())
        self.assertEqual(self.shows("eDP-1"), str(self.pic))
        self.assertIsNone(self.proc.poll(), "the service runs on")


    # ---- one picture per monitor (by Hyprland's description, never by connector) ----

    def picture(self, name):
        f = self.root / name
        f.touch()
        return str(f)

    def set_monitors(self, *monitors):
        """Hyprland's list: (connector, description, x) each; awww's outputs follow it."""
        (self.state / "monitors.json").write_text(json.dumps([
            {"name": n, "description": f"{d} ({n})", "model": d.split()[1], "x": x, "y": 0, "disabled": False} for n, d, x in monitors]))
        (self.state / "outputs").write_text("".join(f"{n}\n" for n, _, _ in monitors))

    def set_session(self, **values):
        tmp = self.session.with_name("session.json.tmp")
        tmp.write_text(json.dumps(dict(json.loads(self.session.read_text()), **values)))
        os.replace(tmp, self.session)

    def shows_now(self, output, picture, secs=6):
        return self.wait_until(lambda: self.shows(output) == picture, secs)

    def test_one_picture_for_all_is_the_default(self):
        self.assertTrue(self.wait_for("eDP-1"), "first picture")
        self.set_monitors(("eDP-1", "Maker A Panel A 0001", 0), ("DP-6", "Maker B Panel B 0002", 2560))
        self.set_session(monitorWallpapers={"Maker A Panel A 0001": self.picture("own.png")})
        self.assertTrue(self.wait_for("DP-6"), "the new monitor shows the common picture")
        self.a_full_pass()
        self.assertEqual(self.shows("eDP-1"), str(self.pic), "own pictures do nothing while perMonitor is off")

    def test_one_per_monitor_and_a_monitor_without_its_own(self):
        own = self.picture("own.png")
        self.set_monitors(("eDP-1", "Maker A Panel A 0001", 0), ("DP-6", "Maker B Panel B 0002", 2560))
        self.set_session(monitorWallpapers={"Maker A Panel A 0001": own})
        self.set_settings(perMonitor=True)
        self.assertTrue(self.shows_now("eDP-1", own), (self.state / "calls").read_text())
        self.assertTrue(self.wait_for("DP-6"), "a monitor without a picture of its own shows the common one")
        # A new picture for one monitor changes only that one, with the transition.
        other = self.picture("other.png")
        calls = len((self.state / "calls").read_text().splitlines())
        self.set_session(monitorWallpapers={"Maker A Panel A 0001": own, "Maker B Panel B 0002": other})
        self.assertTrue(self.shows_now("DP-6", other))
        self.assertEqual((self.state / "calls").read_text().splitlines()[calls:], [f"img DP-6 {other}"])
        self.assertEqual(self.shows("eDP-1"), own)
        # The common picture changes only the monitors without their own.
        self.set_session(monitorWallpapers={"Maker A Panel A 0001": own}, wallpaperPath=other)
        self.assertTrue(self.shows_now("DP-6", other))
        self.assertEqual(self.shows("eDP-1"), own)
        self.assertNotIn("safety net", self.log.read_text(), "changes are not repairs")

    def test_monitor_that_comes_back_gets_its_own_picture(self):
        own = self.picture("own.png")
        self.set_monitors(("eDP-1", "Maker A Panel A 0001", 0))
        self.set_session(monitorWallpapers={"Maker B Panel B 0002": own})
        self.set_settings(perMonitor=True)
        self.assertTrue(self.wait_for("eDP-1"), "first picture")
        # It comes later, under a connector name it never had: its picture goes by its description.
        self.set_monitors(("eDP-1", "Maker A Panel A 0001", 0), ("DP-10", "Maker B Panel B 0002", 2560))
        self.poke()
        self.assertTrue(self.shows_now("DP-10", own), self.log.read_text())
        # Black again after DPMS: the safety net puts its own picture back and logs it.
        (self.state / "shows.DP-10").unlink()
        self.poke()
        self.assertTrue(self.shows_now("DP-10", own))
        line = f"safety net: DP-10 (color: 000000) instead of the picture; awww img --outputs DP-10: exit 0"
        self.assertTrue(self.wait_log(line, times=2), self.log.read_text())
        self.assertEqual(self.shows("eDP-1"), str(self.pic))
        self.assertNotIn("eDP-1", self.log.read_text(), "an output with its picture is not touched")

    def test_two_monitors_of_one_model_by_position(self):
        left, right = self.picture("left.png"), self.picture("right.png")
        # Given out of order: left to right is DP-2, DP-1.
        self.set_monitors(("DP-1", "Maker C Panel C", 2560), ("DP-2", "Maker C Panel C", 0))
        self.set_session(monitorWallpapers={"Maker C Panel C": left, "Maker C Panel C #2": right})
        self.set_settings(perMonitor=True)
        self.assertTrue(self.shows_now("DP-2", left))
        self.assertTrue(self.shows_now("DP-1", right))


class NextTakesTheLock(unittest.TestCase):
    """`drift-wallpaper next` waits for the settings lock and keeps what another writer added."""

    @staticmethod
    def waits_on(proc, lock, secs=10):
        """True once the process (or a child) has the lock file open and blocks on it."""
        lock = str(Path(lock).resolve())
        end = time.time() + secs
        while time.time() < end and proc.poll() is None:
            pids = [proc.pid] + [int(p) for p in Path(f"/proc/{proc.pid}/task/{proc.pid}/children").read_text().split()] \
                if Path(f"/proc/{proc.pid}/task/{proc.pid}/children").exists() else [proc.pid]
            for pid in pids:
                try:
                    if any(os.readlink(fd) == lock for fd in Path(f"/proc/{pid}/fd").iterdir()):
                        return True
                except OSError:
                    pass
            time.sleep(0.02)
        return False

    def test_next_waits_for_the_lock_and_keeps_the_other_writers_key(self):
        sys.path.insert(0, str(SCRIPT.parent))
        from drift_lib.settings import drift_lock, lock_of
        with tempfile.TemporaryDirectory(prefix="drift-wp-lock-") as tmp:
            root = Path(tmp)
            for name in ("a.png", "b.png"):
                (root / name).touch()
            session, settings = root / "state" / "session.json", root / "config" / "settings.json"
            session.parent.mkdir()
            settings.parent.mkdir()
            session.write_text(json.dumps({"wallpaperPath": str(root / "a.png")}))
            env = dict(os.environ, DRIFT_WALLPAPER_SESSION=str(session), DRIFT_WALLPAPER_SETTINGS=str(settings))
            with mock.patch("drift_lib.settings.GRACE", 0), drift_lock(lock_of(settings)):
                proc = subprocess.Popen([str(SCRIPT), "next"], env=env)
                self.assertTrue(self.waits_on(proc, lock_of(settings)), "next waits for the lock")
                self.assertIsNone(proc.poll(), "next waits while the lock is held")
                self.assertEqual(json.loads(session.read_text())["wallpaperPath"], str(root / "a.png"))
                # Another writer's read-modify-write in between: the settings app picks a monitor's picture.
                data = json.loads(session.read_text())
                data["monitorWallpapers"] = {"Panel": "x.png"}
                session.write_text(json.dumps(data))
            self.assertEqual(proc.wait(10), 0)
            data = json.loads(session.read_text())
            self.assertEqual(data["wallpaperPath"], str(root / "b.png"))
            self.assertEqual(data["monitorWallpapers"], {"Panel": "x.png"}, "the key added while it waited is kept")
            self.assertEqual(lock_of(settings).read_text(), "", "the lock is empty again")


if __name__ == "__main__":
    unittest.main()
