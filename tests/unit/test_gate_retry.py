"""The gates' second chance (the commit gate too): a suite that fails runs once
more alone; passing then is a WARN and a flaky.log line, failing again refuses the push or the
commit. Without retry (the full run on main, which goes through test_commit) nothing runs twice.
One run's pool is its share of the cores, and the push gate skips what the commit gate passed on the
same tree.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import io
import sys
import tempfile
import unittest
from contextlib import contextmanager, redirect_stdout
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).parents[2] / "bin"))
from drift_lib import common, testing  # noqa: E402

FIRST = "FAIL  headless Drift bar (strip): FAIL bar at rest: nothing asks for frames; RESULT pass=1 fail=1\n\nrun again while fixing: drift test bar\n"


@contextmanager
def no_copy(commit, repo=None):
    yield Path("/nonexistent")


class GateRetry(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.log = Path(tmp.name) / "flaky.log"
        self.addCleanup(mock.patch.stopall)
        mock.patch.object(testing, "clean_copy", no_copy).start()
        mock.patch.object(testing, "FLAKY_LOG", self.log).start()
        mock.patch.object(testing, "STAGED_PASSED", Path(tmp.name) / "staged-passed").start()
        self.fails, self.warns = common.fails, common.warns

    def gate(self, answers, retry=True):
        calls = []

        def drift_in(copy, args, env):
            calls.append(args)
            return answers[len(calls) - 1]
        out = io.StringIO()
        with mock.patch.object(testing, "drift_in", drift_in), redirect_stdout(out):
            ok = testing.test_in_clean_copy("abcdef1234567", ["lint", "bar"], "commit abcdef1234", retry=retry)
        return ok, calls, out.getvalue()

    def test_fails_once_passes_alone_is_a_warn(self):
        ok, calls, out = self.gate([(1, FIRST), (0, "")])
        self.assertTrue(ok, out)
        self.assertEqual(calls, [["lint", "bar"], ["lint", "bar"]])
        self.assertEqual(common.fails, self.fails)
        self.assertIn("WARN  flaky: bar: headless Drift bar", out)
        line = self.log.read_text().splitlines()
        self.assertEqual(len(line), 1)
        self.assertEqual(line[0].split("\t")[1:3], ["abcdef1234", "bar"])

    def test_fails_twice_refuses(self):
        ok, calls, out = self.gate([(1, FIRST), (1, FIRST)])
        self.assertFalse(ok)
        self.assertEqual(len(calls), 2)
        self.assertFalse(self.log.exists())
        common.fails = self.fails

    def test_lint_alone_failing_is_not_retried(self):
        ok, calls, out = self.gate([(1, "FAIL  parts/x/part.json: bad\n")])
        self.assertFalse(ok)
        self.assertEqual(len(calls), 1)
        common.fails = self.fails

    def test_without_retry_nothing_runs_twice(self):
        ok, calls, out = self.gate([(1, FIRST)], retry=False)
        self.assertFalse(ok)
        self.assertEqual(len(calls), 1)
        common.fails = self.fails

    def test_the_commit_gate_retries_too(self):
        seen = {}

        def gate(sha, args, what, retry=False):
            seen.update(what=what, retry=retry)
            return True
        with mock.patch.object(testing, "staged_commit", lambda: ("abcdef1234567", "tree1234567")), \
                mock.patch.object(testing, "passed_before", lambda tree, clean=False: False), \
                mock.patch.object(testing, "staged_paths", lambda: ["parts/time/Popout.qml"]), \
                mock.patch.object(testing, "test_in_clean_copy", gate), redirect_stdout(io.StringIO()):
            testing.tests(staged=True)
        self.assertEqual(seen, {"what": "staged", "retry": True})

    def test_a_run_takes_its_share_of_the_cores(self):
        with mock.patch.object(testing.os, "cpu_count", lambda: 16), mock.patch.dict(testing.os.environ, {"DRIFT_TEST_SLOTS": "2"}):
            self.assertEqual(testing.pool_size(30), 8)
            self.assertEqual(testing.pool_size(3), 3)
        with mock.patch.object(testing.os, "cpu_count", lambda: 4), mock.patch.dict(testing.os.environ, {"DRIFT_TEST_SLOTS": "8"}):
            self.assertEqual(testing.pool_size(30), 1)

    def push(self, paths):
        """The push gate on commit abc (tree t1) changing paths; the args it tested, or None."""
        seen = []
        with mock.patch.object(testing, "git_out", lambda *a, env=None: "t1" if a[-1].endswith("{tree}") else "abc"), \
                mock.patch.object(testing, "passed_before", lambda tree, clean=False: False), \
                mock.patch.object(testing, "changed_paths", lambda sha: paths), \
                mock.patch.object(testing, "test_in_clean_copy", lambda sha, args, what, retry=False: seen.append(args) or True), \
                redirect_stdout(io.StringIO()):
            testing.tests(changed="abc")
        return seen[0] if seen else None

    def test_the_push_gate_skips_what_the_commit_gate_passed(self):
        # The same suites on the same tree ran in the commit gate; the push gate does not run them again.
        names, _ = testing.suites_for(["parts/time/Popout.qml"])
        self.assertIsNotNone(self.push(["parts/time/Popout.qml"]))
        testing.mark_staged_passed("t1", names)
        self.assertIsNone(self.push(["parts/time/Popout.qml"]))

    def test_the_push_gate_runs_what_the_commit_gate_did_not(self):
        # Two commits: the last one's commit gate ran only its own file's suites.
        testing.mark_staged_passed("t1", testing.suites_for(["parts/time/Popout.qml"])[0])
        self.assertIsNotNone(self.push(["parts/time/Popout.qml", "surfaces/dock/Dock.qml"]))
        testing.mark_staged_passed("t2", testing.ALL)  # another tree counts for nothing
        self.assertIsNotNone(self.push(["parts/time/Popout.qml", "surfaces/dock/Dock.qml"]))
        testing.mark_staged_passed("t1", testing.ALL)
        self.assertIsNone(self.push(["parts/time/Popout.qml", "surfaces/dock/Dock.qml"]))

    def test_a_failed_commit_gate_marks_nothing(self):
        with mock.patch.object(testing, "staged_commit", lambda: ("abcdef1234567", "t1")), \
                mock.patch.object(testing, "passed_before", lambda tree, clean=False: False), \
                mock.patch.object(testing, "staged_paths", lambda: ["parts/time/Popout.qml"]), \
                mock.patch.object(testing, "test_in_clean_copy", lambda *a, **k: False), redirect_stdout(io.StringIO()):
            testing.tests(staged=True)
        self.assertEqual(testing.staged_passes(), {})

    def test_the_full_run_on_main_has_no_retry(self):
        # drift test --fresh and drift update --test run test_commit, which never calls the gate.
        import inspect
        self.assertNotIn("test_in_clean_copy", inspect.getsource(testing.test_commit))


if __name__ == "__main__":
    unittest.main()
