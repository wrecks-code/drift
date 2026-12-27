"""`drift doctor` says when the git hooks are off or point elsewhere, and whether this code passed
`drift test` on this machine; it runs no suite itself.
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
from drift_lib import common, doctor, testing  # noqa: E402
from drift_lib.common import git_env  # noqa: E402


class Code(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="drift-doctor-code-")
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.repo = self.root / "repo"
        (self.repo / "tests").mkdir(parents=True)
        (self.repo / "tests/a").write_text("a\n")
        env = git_env(GIT_AUTHOR_NAME="t", GIT_AUTHOR_EMAIL="t@t", GIT_COMMITTER_NAME="t", GIT_COMMITTER_EMAIL="t@t")
        for args in (["init", "-q"], ["add", "-A"], ["commit", "-q", "-m", "x"]):
            subprocess.run(["git", *args], cwd=self.repo, env=env, check=True, capture_output=True)
        for target, name, value in ((doctor, "REPO", self.repo), (testing, "TESTS", self.repo / "tests"),
                                    (testing, "PASSED", self.root / "state/test-passed"), (common, "quiet", False),
                                    (testing, "DAILY", self.root / "state/daily-test.json"), (doctor, "daily_on", lambda: False)):
            p = mock.patch.object(target, name, value)
            p.start()
            self.addCleanup(p.stop)

    def hooks(self, path):
        subprocess.run(["git", "-C", str(self.repo), "config", "core.hooksPath", path], env=git_env(), check=True)

    def doctor(self):
        out = io.StringIO()
        with redirect_stdout(out):
            doctor.check_code()
        return out.getvalue()

    def test_hooks_off(self):
        self.assertIn("WARN  git hooks off", self.doctor())

    def test_hooks_elsewhere(self):
        self.hooks("/somewhere/else")
        self.assertIn("WARN  git hooks point at /somewhere/else", self.doctor())

    def test_hooks_on(self):
        self.hooks("hooks")
        self.assertIn("ok    git hooks on", self.doctor())

    def code_line(self, **kw):
        out = io.StringIO()
        tree = testing.work_tree()
        head = testing.git_out("rev-parse", "HEAD^{tree}")
        with redirect_stdout(out):
            doctor.check_tested(tree, head, **{"daily": {}, "timer": False, **kw})
        return out.getvalue()

    def test_tested_or_not(self):
        self.assertRegex(self.doctor(), r"ok    this code \([0-9a-f]{10}\) (passed|has not run)")
        testing.mark_passed(testing.work_tree())
        self.assertRegex(self.doctor(), r"ok    this code \([0-9a-f]{10}\) passed")

    def test_a_pulled_commit_not_tested_here_is_a_note(self):
        # After `drift update`: main's merge, tested by the pusher's hook, not as this tree.
        out = self.code_line()
        self.assertIn("ok    this code", out)
        self.assertIn("`drift test --daily on`", out)
        self.assertIn("the daily run tests main next", self.code_line(timer=True))
        self.assertNotIn("WARN", out)

    def test_changes_nobody_committed_warn(self):
        (self.repo / "tests/a").write_text("changed\n")
        self.assertIn("WARN  this code", self.code_line())
        testing.mark_passed(testing.work_tree())
        self.assertIn("ok    this code", self.code_line())

    def test_the_daily_run(self):
        tree = testing.work_tree()
        self.assertIn("failed the daily run", self.code_line(daily={"tree": tree, "passed": False}))
        out = io.StringIO()
        with redirect_stdout(out):
            doctor.check_daily({})
            doctor.check_daily({"time": 0, "commit": "a" * 40, "tree": tree, "passed": False, "failed": ["bar", "osd"], "log": "/x.log"})
            doctor.check_daily({"time": 0, "commit": "b" * 40, "tree": tree, "passed": True})
        lines = out.getvalue().splitlines()
        self.assertEqual(len(lines), 2)
        self.assertRegex(lines[0], r"^WARN  daily run: main aaaaaaaaaa failed \(.*\): bar, osd \(log: /x.log\)$")
        self.assertRegex(lines[1], r"^ok    daily run: main bbbbbbbbbb passed")

    def test_no_suite_runs(self):
        self.assertFalse(hasattr(doctor, "run_unit") or hasattr(doctor, "run_headless"))


if __name__ == "__main__":
    unittest.main()
