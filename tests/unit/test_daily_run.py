"""The daily run: `drift test --fresh` / `--daily run` fetch `origin/main` and test it in a
clean copy, so a file never added fails; the result is kept, a passing run writes the stamp, a red
run notifies, and so does the first green one after it. Main's code tested before is skipped, and
the timer's run waits a day between runs and while a fullscreen window has the focus. Nothing of
the session's display reaches the run.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import io
import subprocess
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).parents[2] / "bin"))
from drift_lib import common, testing, update  # noqa: E402
from drift_lib.common import git_env  # noqa: E402

# Stands in for the clean copy's own `drift test`: red while needed.txt is missing from the commit.
FAKE_DRIFT = """#!/usr/bin/python3
import os, sys
from pathlib import Path
here = Path(__file__).resolve().parents[1]
print("display=" + os.environ.get("WAYLAND_DISPLAY", "-") + " qpa=" + os.environ.get("QT_QPA_PLATFORM", "-"))
if not (here / "needed.txt").exists():
    print("FAIL  unit: needed.txt is missing")
    print("run again while fixing: drift test unit selftest")
    sys.exit(1)
print("ok    all passed")
"""
ENV = git_env(GIT_AUTHOR_NAME="t", GIT_AUTHOR_EMAIL="t@t", GIT_COMMITTER_NAME="t", GIT_COMMITTER_EMAIL="t@t")


class Daily(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="drift-daily-")
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.origin, self.repo = self.root / "origin.git", self.root / "repo"
        self.git(self.root, "init", "-q", "--bare", "-b", "main", str(self.origin))
        self.git(self.root, "clone", "-q", str(self.origin), str(self.repo))
        self.git(self.repo, "checkout", "-q", "-b", "main")
        (self.repo / "bin").mkdir()
        (self.repo / "tests").mkdir()
        (self.repo / "tests/keep").write_text("")
        (self.repo / "bin/drift").write_text(FAKE_DRIFT)
        (self.repo / "bin/drift").chmod(0o755)
        (self.repo / "needed.txt").write_text("x\n")
        self.push("first")
        self.notes = []
        state = self.root / "state"
        for name, value in (("TESTS", self.repo / "tests"), ("PASSED", state / "test-passed"),
                            ("DAILY", state / "daily-test.json"), ("DAILY_LOG", state / "daily-test.log"),
                            ("SHOWCASE_LOG", state / "daily-showcase.log"), ("PUSHED", state / "main-pushed"),
                            ("notify", lambda title, body: self.notes.append(title)), ("busy", lambda: False)):
            p = mock.patch.object(testing, name, value)
            p.start()
            self.addCleanup(p.stop)
        # The update lock of its own: the machine's is held while a real `drift test --fresh`
        # or `drift update` runs, and then fresh() here would only say "a full test is running".
        p = mock.patch.object(update, "LOCK", state / "updates/lock")
        p.start()
        self.addCleanup(p.stop)
        for name, value in (("fails", 0), ("quiet", True)):
            p = mock.patch.object(common, name, value)
            p.start()
            self.addCleanup(p.stop)
        p = mock.patch.dict("os.environ", {"WAYLAND_DISPLAY": "wayland-1", "DISPLAY": ":0"})
        p.start()
        self.addCleanup(p.stop)

    def git(self, cwd, *args):
        subprocess.run(["git", *args], cwd=cwd, env=ENV, check=True, capture_output=True)

    def push(self, msg):
        self.git(self.repo, "add", "-A")
        self.git(self.repo, "commit", "-q", "-m", msg)
        self.git(self.repo, "push", "-q", "origin", "main")

    def fresh(self, **kw):
        out = io.StringIO()
        with redirect_stdout(out):
            testing.fresh(**kw)
        return out.getvalue()

    def test_green_writes_the_stamp_and_the_tree(self):
        self.fresh()
        state = testing.daily_state()
        self.assertTrue(state["passed"])
        self.assertEqual(state["tree"], testing.git_out("rev-parse", "origin/main^{tree}"))
        self.assertIn(state["tree"], testing.passed_trees())
        self.assertEqual(self.notes, [])
        # Offscreen, never the session's display.
        self.assertIn("display=- qpa=offscreen", testing.DAILY_LOG.read_text())
        self.assertNotIn("drift-clean-", testing.git_out("worktree", "list"))

    # The showcase checks: tests/showcase/make.sh --check after a green run, never in the
    # session's display; a red check is a red run.
    def showcase(self, script):
        (self.repo / "tests/showcase").mkdir(exist_ok=True)
        (self.repo / "tests/showcase/make.sh").write_text(script)
        self.push("showcase")

    def test_showcase_runs_without_the_desktop(self):
        self.showcase('echo "WAYLAND_DISPLAY=${WAYLAND_DISPLAY-none} DISPLAY=${DISPLAY-none}"\necho "check power_fullscreen: ok"\n')
        with mock.patch.dict("os.environ", {"WAYLAND_DISPLAY": "wayland-1", "DISPLAY": ":0"}):
            self.fresh()
        state = testing.daily_state()
        self.assertTrue(state["passed"])
        self.assertEqual(state["showcase"]["checks"], {"power_fullscreen": "ok"})
        self.assertIn("WAYLAND_DISPLAY=none DISPLAY=none", testing.SHOWCASE_LOG.read_text())
        self.assertIn("showcase checks: 1 of 1 ok", testing.daily_line()[1])

    def test_a_red_showcase_check_is_a_red_run(self):
        self.showcase('echo "check power_fullscreen: ok"\n'
                      'echo "check clipboard_fullscreen: FAIL a window on DP-2"\nexit 1\n')
        self.fresh()
        state = testing.daily_state()
        self.assertFalse(state["passed"])
        self.assertEqual(state["failed"], ["showcase clipboard_fullscreen"])
        self.assertEqual(state["showcase"]["checks"], {"power_fullscreen": "ok", "clipboard_fullscreen": "FAIL a window on DP-2"})
        self.assertNotIn(state["tree"], testing.passed_trees(), "no stamp: drift update must not trust it")
        self.assertEqual(self.notes, ["Drift: the daily test failed"])
        out = io.StringIO()
        with redirect_stdout(out), mock.patch.object(testing, "daily_on", lambda: False):
            testing.last()
        self.assertIn("showcase clipboard_fullscreen: FAIL a window on DP-2", out.getvalue())
        self.assertIn("1 of 2 ok", out.getvalue())

    def test_a_showcase_check_that_passes_alone_is_a_warning(self):
        self.showcase('[ $# -gt 1 ] && { echo "check $2: ok"; echo "again: $*" >&2; exit 0; }\n'
                      'echo "check power_fullscreen: ok"\necho "check late: FAIL too early"\nexit 1\n')
        out = io.StringIO()
        with redirect_stdout(out):
            testing.fresh()
        self.assertIn("flaky: showcase late: FAIL too early (passed when run again alone)", out.getvalue())
        self.assertEqual(testing.daily_state()["showcase"]["checks"], {"power_fullscreen": "ok", "late": "ok"})
        self.assertTrue(testing.daily_state()["passed"])

    def test_showcase_without_its_programs_is_skipped(self):
        self.showcase('echo "showcase: missing: grim wtype (drift deps)"\nexit 1\n')
        self.fresh()
        state = testing.daily_state()
        self.assertTrue(state["passed"])
        self.assertEqual(state["showcase"], {"skipped": "missing grim wtype (drift deps)"})

    def test_no_showcase_after_red_suites(self):
        self.showcase("echo \"check x: ok\"\n")
        self.git(self.repo, "rm", "-q", "needed.txt")
        self.push("red")
        self.fresh()
        self.assertNotIn("showcase", testing.daily_state())

    def test_a_file_never_added_is_red_and_notifies_then_green_once(self):
        self.fresh()
        # Committed without needed.txt, though the working copy still has it.
        self.git(self.repo, "rm", "-q", "--cached", "needed.txt")
        self.git(self.repo, "commit", "-q", "-m", "forgot")
        self.git(self.repo, "push", "-q", "origin", "main")
        self.assertTrue((self.repo / "needed.txt").exists())
        self.fresh()
        state = testing.daily_state()
        self.assertFalse(state["passed"])
        self.assertEqual(state["failed"], ["unit", "selftest"])
        self.assertEqual(self.notes, ["Drift: the daily test failed"])
        self.assertEqual(testing.daily_line()[0], "WARN")
        self.push("added")
        self.fresh()
        self.assertTrue(testing.daily_state()["passed"])
        self.assertEqual(self.notes, ["Drift: the daily test failed", "Drift: the daily test passes again"])

    def test_tested_code_is_skipped_unless_forced(self):
        self.fresh()
        first = testing.daily_state()["time"]
        self.assertIn("skipped", self.fresh(now=first + 5))
        self.assertEqual(testing.daily_state()["time"], first)
        self.fresh(force=True, now=first + 5)
        self.assertEqual(testing.daily_state()["time"], first + 5)

    def test_the_timer_waits_a_day_and_for_no_fullscreen(self):
        self.fresh(now=1000)
        (self.repo / "more.txt").write_text("y\n")
        self.push("moved")
        self.assertIn("later", self.fresh(scheduled=True, now=1000 + 3600))
        self.assertEqual(testing.daily_state()["time"], 1000)
        with mock.patch.object(testing, "busy", lambda: True):
            self.assertIn("fullscreen", self.fresh(scheduled=True, now=1000 + testing.DAILY_GAP))
        self.fresh(scheduled=True, now=1000 + testing.DAILY_GAP)
        self.assertEqual(testing.daily_state()["time"], 1000 + testing.DAILY_GAP)

    def test_a_push_to_main_does_not_wait_a_day(self):
        self.fresh(now=1000)
        (self.repo / "more.txt").write_text("y\n")
        self.push("moved")
        sha = testing.git_out("rev-parse", "HEAD")
        started = []
        with mock.patch.object(testing, "daily_on", lambda: True), mock.patch.object(testing.subprocess, "run", lambda cmd, **kw: started.append(cmd)):
            with redirect_stdout(io.StringIO()):
                testing.daily_soon(sha)
        self.assertEqual(started, [["systemctl", "--user", "start", "--no-block", "drift-daily-test.service"]])
        with mock.patch.object(testing, "busy", lambda: True):
            self.assertIn("fullscreen", self.fresh(scheduled=True, now=1000 + 60))
        self.assertEqual(testing.pushed(), sha, "kept for the next hour's timer")
        self.fresh(scheduled=True, now=1000 + 60)
        self.assertEqual((testing.daily_state()["time"], testing.daily_state()["commit"]), (1000 + 60, sha))
        self.assertEqual(testing.pushed(), "")

    def test_a_push_that_never_came_does_not_hold_the_run(self):
        self.fresh(now=1000)
        testing.PUSHED.write_text("f" * 40 + "\n")
        with mock.patch.object(testing, "PUSH_WAIT", 0):
            self.assertIn("skipped", self.fresh(scheduled=True, now=1000 + 60))
        self.assertEqual(testing.pushed(), "")

    def test_no_run_after_a_push_without_the_daily_run(self):
        with mock.patch.object(testing, "daily_on", lambda: False):
            testing.daily_soon("a" * 40)
        self.assertEqual(testing.pushed(), "")

    def test_failed_suites(self):
        self.assertEqual(testing.failed_suites("x\nrun again while fixing: drift test bar osd\n"), ["bar", "osd"])
        self.assertEqual(testing.failed_suites("FAIL  lint: x\nok    y\n"), ["lint: x"])


class Units(unittest.TestCase):
    def test_low_priority_and_off_by_default(self):
        systemd = Path(__file__).parents[2] / "systemd"
        service = (systemd / "drift-daily-test.service").read_text()
        for line in ("Nice=19", "IOSchedulingClass=idle", "CPUWeight=idle", "ConditionACPower=true",
                     "ExecStart=%h/.local/bin/drift test --daily run"):
            self.assertIn(line, service.splitlines())
        # Enabled only by `drift test --daily on`: the service has no [Install], install enables nothing.
        self.assertNotIn("[Install]", service)
        self.assertNotIn("drift-daily-test", (Path(__file__).parents[2] / "bin/drift_lib/install.py").read_text())


if __name__ == "__main__":
    unittest.main()
