"""drift-lock: it locks with Screen & Sleep's hypridle stopped, and a lock screen that ends
without unlocking (a crash, `pkill -9 hyprlock`) comes back. Against stand-ins for hyprlock
(`dl-lock-…`), systemctl, loginctl, systemd-run and logger, in a runtime folder of its own with a
Wayland socket of its own: nothing locks, no real lock screen is looked at or touched.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import os
import secrets
import signal
import socket
import subprocess
import tempfile
import time
import unittest
from pathlib import Path

TOOL = Path(__file__).parents[2] / "bin/drift-lock"

# The lock screen (named per test, see setUp): one line per start in locker.log; the n-th line of `modes` says what the n-th
# start does: "fail" exits 1 at once, anything else holds until $STUBS/unlock appears (the user's
# password), then exits 0.
LOCKER = """#!/bin/bash
echo "start $*" >>"$STUBS/locker.log"
n=$(wc -l <"$STUBS/locker.log")
mode=$(sed -n "${n}p" "$STUBS/modes" 2>/dev/null)
[[ $mode == fail ]] && exit 1
echo $$ >"$STUBS/locker.pid"
while [[ ! -e $STUBS/unlock ]]; do sleep 0.05; done
rm -f "$STUBS/unlock"
exit 0
"""
# `systemctl --user is-active drift-idle.service`: active while $STUBS/idle exists.
SYSTEMCTL = """#!/bin/sh
echo "systemctl $*" >>"$STUBS/calls"
[ -e "$STUBS/idle" ]
"""
# logind's Lock signal reaches hypridle, whose lock_cmd (parts/idle/apply.py) starts the hold;
# without $STUBS/hypridle nobody listens.
LOGINCTL = """#!/bin/sh
echo "loginctl $*" >>"$STUBS/calls"
[ -e "$STUBS/hypridle" ] && setsid -f "$DRIFT_LOCK_TOOL" --hold "$DRIFT_LOCK_LOCKER" -c from-hypridle </dev/null >/dev/null 2>&1
exit 0
"""
# Starts the command after `--` (as a scope would, without one).
SYSTEMD_RUN = """#!/bin/sh
echo "systemd-run $*" >>"$STUBS/calls"
while [ "$1" != "--" ]; do shift; done
shift
exec "$@"
"""


class DriftLock(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="drift-lock-test-")
        self.tmp = Path(tmp.name)
        self.stubs = self.tmp / "stubs"
        self.run_dir = self.tmp / "run"
        self.stubs.mkdir()
        self.run_dir.mkdir(mode=0o700)
        # drift-lock asks pgrep whether a lock screen of this user runs, machine-wide: a name of
        # its own per test, or another test run beside this one (parallel gates) counts as locked
        #. 14 characters: pgrep -x matches the first 15 of a process name.
        self.locker = f"dl-lock-{secrets.token_hex(3)}"
        for name, text in ((self.locker, LOCKER), ("systemctl", SYSTEMCTL), ("loginctl", LOGINCTL),
                           ("systemd-run", SYSTEMD_RUN), ("logger", "#!/bin/sh\nexit 0\n")):
            (self.stubs / name).write_text(text)
            (self.stubs / name).chmod(0o755)
        # Hyprland's socket: there while the session runs.
        self.wayland = socket.socket(socket.AF_UNIX)
        self.wayland.bind(str(self.run_dir / "wayland-test"))
        self.env = {"PATH": f"{self.stubs}:/usr/bin:/bin", "HOME": str(self.tmp), "STUBS": str(self.stubs),
                    "XDG_RUNTIME_DIR": str(self.run_dir), "XDG_CONFIG_HOME": str(self.tmp / "cfg"),
                    "WAYLAND_DISPLAY": "wayland-test", "DRIFT_LOCK_LOCKER": self.locker,
                    "DRIFT_LOCK_TOOL": str(TOOL), "DRIFT_LOCK_WAIT": "20", "DRIFT_LOCK_QUICK": "60"}
        self.addCleanup(tmp.cleanup)
        self.addCleanup(self.wayland.close)
        self.addCleanup(self.end_all)

    def end_all(self):
        """Unlock, then end whatever of this test still runs (its holds and lock screens carry the
        temp folder in their command line)."""
        (self.stubs / "unlock").touch()
        self.wait(lambda: not self.running(), 3)
        subprocess.run(["pkill", "-9", "-f", str(self.tmp)], check=False)

    def running(self):
        return subprocess.run(["pgrep", "-f", str(self.tmp)], capture_output=True).returncode == 0

    # 20 s, like DRIFT_LOCK_WAIT above: the stub lock screen starts through setsid and systemd-run,
    # which takes seconds on a loaded machine (several test runs at once); a pass returns as
    # soon as it holds. DRIFT_LOCK_QUICK 60: every stub run counts as a quick failure, however slow.
    def wait(self, ok, seconds=20):
        end = time.monotonic() + seconds
        while time.monotonic() < end:
            if ok():
                return True
            time.sleep(0.05)
        return ok()

    def lock(self, *args, **env):
        return subprocess.run([str(TOOL), *args], env={**self.env, **env}, capture_output=True, text=True, timeout=60)

    def starts(self):
        log = self.stubs / "locker.log"
        return log.read_text().splitlines() if log.exists() else []

    def calls(self):
        log = self.stubs / "calls"
        return log.read_text().splitlines() if log.exists() else []

    def locker_pid(self, starts):
        self.assertTrue(self.wait(lambda: len(self.starts()) >= starts and (self.stubs / "locker.pid").exists()), self.starts())
        return int((self.stubs / "locker.pid").read_text())

    def test_screen_and_sleep_off_locks_directly(self):
        # drift-idle not running, nobody answers logind.
        r = self.lock()
        self.assertEqual(r.returncode, 0, r.stderr)
        self.locker_pid(1)
        self.assertEqual(self.starts(), [f"start -c {self.tmp}/cfg/drift/hyprlock.conf"])
        self.assertNotIn("loginctl lock-session", self.calls())
        # Out of the caller's cgroup, in a scope of its own.
        self.assertTrue(any(c.startswith("systemd-run --user --scope") and "--unit=drift-lock" in c for c in self.calls()), self.calls())
        # Locked already: a second press starts nothing.
        self.assertEqual(self.lock().returncode, 0)
        time.sleep(0.3)
        self.assertEqual(len(self.starts()), 1)

    def test_with_drift_idle_it_asks_logind(self):
        (self.stubs / "idle").touch()
        (self.stubs / "hypridle").touch()
        r = self.lock()
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("loginctl lock-session", self.calls())
        self.locker_pid(1)
        time.sleep(0.3)
        self.assertEqual(self.starts(), ["start -c from-hypridle"], "the lock screen hypridle starts, no second one")

    def test_drift_idle_that_does_not_answer_still_locks(self):
        # drift-idle active, hypridle stuck: after the wait, the lock screen directly. Only the
        # wait for logind is short; the one for the direct start keeps its margin.
        (self.stubs / "idle").touch()
        r = self.lock(DRIFT_LOCK_WAIT="1", DRIFT_LOCK_START_WAIT="20")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("loginctl lock-session", self.calls())
        self.locker_pid(1)
        self.assertIn("did not start the lock screen", r.stderr)

    def test_a_killed_lock_screen_comes_back(self):
        # `pkill -9 hyprlock` while locked: back at a password field, not at "locker crashed".
        self.assertEqual(self.lock().returncode, 0)
        os.kill(self.locker_pid(1), signal.SIGKILL)
        self.locker_pid(2)
        self.assertTrue(self.wait(lambda: len(self.starts()) == 2))
        # Unlocked: the hold ends, nothing starts again.
        (self.stubs / "unlock").touch()
        self.assertTrue(self.wait(lambda: not self.running()), "the hold ended after the unlock")
        self.assertEqual(len(self.starts()), 2)

    def test_hold_unlocked_ends_and_one_hold_at_a_time(self):
        first = subprocess.Popen([str(TOOL), "--hold", self.locker], env={**self.env, "DRIFT_LOCK_SCOPED": "1"})
        self.locker_pid(1)
        # A second hold (hypridle's lock_cmd while one runs) leaves it.
        second = self.lock("--hold", self.locker, DRIFT_LOCK_SCOPED="1")
        self.assertEqual(second.returncode, 0)
        self.assertEqual(len(self.starts()), 1)
        (self.stubs / "unlock").touch()
        self.assertEqual(first.wait(30), 0)

    def test_a_look_at_the_lock_file_does_not_stop_the_hold(self):
        # up() looks with `flock -n <file> true`, which holds the file for a moment (on a busy
        # machine for longer). A hold that meets that look still starts the lock screen.
        guard = self.run_dir / "drift-lock.hold"
        look = subprocess.Popen(["flock", str(guard), "sleep", "0.5"])
        self.addCleanup(look.wait)
        self.assertTrue(self.wait(lambda: subprocess.run(["flock", "-n", str(guard), "true"]).returncode != 0, 5))
        first = subprocess.Popen([str(TOOL), "--hold", self.locker], env={**self.env, "DRIFT_LOCK_SCOPED": "1"})
        self.locker_pid(1)
        (self.stubs / "unlock").touch()
        self.assertEqual(first.wait(30), 0)

    def test_gives_up_after_three_quick_failures(self):
        (self.stubs / "modes").write_text("fail\nfail\nfail\nfail\nfail\n")
        r = self.lock("--hold", self.locker, DRIFT_LOCK_SCOPED="1")
        self.assertEqual(r.returncode, 3, r.stderr)
        self.assertEqual(len(self.starts()), 3)
        self.assertIn("giving up", r.stderr)

    def test_not_started_again_once_hyprland_is_gone(self):
        (self.stubs / "modes").write_text("fail\n")
        os.unlink(self.run_dir / "wayland-test")
        r = self.lock("--hold", self.locker, DRIFT_LOCK_SCOPED="1")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(len(self.starts()), 1)

    def test_without_a_lock_screen_it_says_so(self):
        r = self.lock(DRIFT_LOCK_LOCKER="dl-missing")
        self.assertEqual(r.returncode, 1)
        self.assertEqual(r.stderr.strip(), "dl-missing is not installed.")


if __name__ == "__main__":
    unittest.main()
