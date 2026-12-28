"""The gate's second chance: a suite that fails runs once more alone; passing then is a WARN and a
flaky.log line, failing again refuses the push. One run's pool is its share of the cores.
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

    def test_a_run_takes_its_share_of_the_cores(self):
        with mock.patch.object(testing.os, "cpu_count", lambda: 16), mock.patch.dict(testing.os.environ, {"DRIFT_TEST_SLOTS": "2"}):
            self.assertEqual(testing.pool_size(30), 8)
            self.assertEqual(testing.pool_size(3), 3)
        with mock.patch.object(testing.os, "cpu_count", lambda: 4), mock.patch.dict(testing.os.environ, {"DRIFT_TEST_SLOTS": "8"}):
            self.assertEqual(testing.pool_size(30), 1)

    def test_the_full_run_on_main_has_no_retry(self):
        # drift test --fresh and drift update --test run test_commit, which never calls the gate.
        import inspect
        self.assertNotIn("test_in_clean_copy", inspect.getsource(testing.test_commit))


if __name__ == "__main__":
    unittest.main()
