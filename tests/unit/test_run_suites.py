"""A plain full `drift test`: a suite that failed beside the others runs once more, alone, and Ctrl+C
reaches the programs of a run that was started in the background.
Run: python3 -m unittest tests.unit.test_run_suites"""
import io
import signal
import sys
import unittest
from contextlib import nullcontext, redirect_stdout
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).parents[2] / "bin"))
from drift_lib import common, testing  # noqa: E402


class Full(unittest.TestCase):
    def run_full(self, suites, clean=False):
        out = io.StringIO()
        stand_in = dict(SUITES=suites, SECONDS={}, lint=lambda: None, test_tools=lambda: None, test_slot=nullcontext, work_tree=lambda: "tree",
                        passed_before=lambda *a, **k: False, in_clean_copy=lambda: clean, mark_passed=mock.Mock())
        with mock.patch.multiple(testing, **stand_in), mock.patch.multiple(common, fails=0, warns=0, items=[]), redirect_stdout(out):
            testing.tests()
            return common.fails, testing.mark_passed.called, out.getvalue()

    def suite(self, bad_runs):
        runs = []

        def run():
            runs.append(1)
            testing.report("FAIL" if len(runs) <= bad_runs else "ok", "late")
        return run, runs

    def test_passes_alone(self):
        once, runs = self.suite(1)
        fails, passed, out = self.run_full({"once": once, "fine": self.suite(0)[0]})
        self.assertEqual((fails, passed, len(runs)), (0, True, 2), out)
        self.assertIn("flaky: once failed beside the other suites and passed alone", out)

    def test_fails_alone_too(self):
        always, runs = self.suite(9)
        fails, passed, out = self.run_full({"always": always, "fine": self.suite(0)[0]})
        self.assertEqual((fails > 0, passed, len(runs)), (True, False, 2), out)
        self.assertIn("run again while fixing: drift test always", out)

    def test_the_clean_copys_caller_does_it_itself(self):
        once, runs = self.suite(1)
        self.assertEqual((self.run_full({"once": once}, clean=True)[0], len(runs)), (1, 1))

    def test_the_daily_run_asks_for_it(self):
        once, runs = self.suite(1)
        with mock.patch.dict(testing.os.environ, {"DRIFT_TEST_AGAIN": "1"}):
            self.assertEqual((self.run_full({"once": once}, clean=True)[0], len(runs)), (0, 2))
            self.assertNotIn("DRIFT_TEST_AGAIN", testing.os.environ)

    def test_ctrl_c_is_not_ignored(self):
        seen = []
        old = signal.signal(signal.SIGINT, signal.SIG_IGN)
        try:
            self.run_full({"look": lambda: seen.append(signal.getsignal(signal.SIGINT))})
        finally:
            signal.signal(signal.SIGINT, old)
        self.assertEqual(seen, [signal.default_int_handler])


if __name__ == "__main__":
    unittest.main()
