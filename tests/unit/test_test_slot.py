"""drift test's machine-wide slots: with one slot, runs started at once go one after
another, the waiting ones say so once; a run inside one that holds a slot takes none.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import os
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path

BIN = Path(__file__).parents[2] / "bin"
# One "run": take the slot, note start and end, hold it for a moment.
HOLDER = """
import os, sys, time
sys.path.insert(0, sys.argv[1])
from drift_lib.testing import test_slot
with test_slot():
    print("start", time.monotonic(), flush=True)
    release = os.environ.get("RELEASE")
    if release:
        # Held until the test lets go: both runs must be inside at the same time.
        open(os.environ["INSIDE"] + "." + str(os.getpid()), "w").close()
        while not os.path.exists(release):
            time.sleep(0.05)
    else:
        time.sleep(0.6)
    print("end", time.monotonic(), flush=True)
"""


class Slots(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.env = {**os.environ, "XDG_CACHE_HOME": tmp.name, "DRIFT_TEST_SLOTS": "1"}
        self.env.pop("DRIFT_TEST_SLOT_HELD", None)

    def runs(self, k, **env):
        ps = [subprocess.Popen([sys.executable, "-c", HOLDER, str(BIN)], env={**self.env, **env}, stdout=subprocess.PIPE, text=True)
              for _ in range(k)]
        outs = [p.communicate(timeout=60)[0] for p in ps]
        self.assertTrue(all(p.returncode == 0 for p in ps), outs)
        return outs

    @staticmethod
    def span(out):
        times = {line.split()[0]: float(line.split()[1]) for line in out.splitlines() if line.split()[0] in ("start", "end")}
        return times["start"], times["end"]

    def test_one_slot_runs_one_after_another(self):
        outs = self.runs(3)
        spans = sorted(self.span(o) for o in outs)
        self.assertTrue(all(spans[i][1] <= spans[i + 1][0] for i in range(2)), spans)
        waits = [o.count("waiting for a test slot (1 busy)") for o in outs]
        self.assertEqual(sorted(waits), [0, 1, 1], outs)

    def test_two_slots_two_at_once(self):
        with tempfile.TemporaryDirectory() as tmp:
            release, inside = Path(tmp) / "release", Path(tmp) / "inside"
            env = {**self.env, "DRIFT_TEST_SLOTS": "2", "RELEASE": str(release), "INSIDE": str(inside)}
            ps = [subprocess.Popen([sys.executable, "-c", HOLDER, str(BIN)], env=env, stdout=subprocess.PIPE, text=True) for _ in range(2)]
            end = time.monotonic() + 60
            while len(list(Path(tmp).glob("inside.*"))) < 2 and time.monotonic() < end:
                time.sleep(0.05)
            both = len(list(Path(tmp).glob("inside.*")))
            release.touch()
            outs = [p.communicate(timeout=60)[0] for p in ps]
            self.assertEqual(both, 2, outs)
            self.assertFalse(any("waiting" in o for o in outs), outs)

    def test_a_run_inside_one_that_holds_a_slot_takes_none(self):
        start = time.monotonic()
        outs = self.runs(2, DRIFT_TEST_SLOT_HELD="1")
        self.assertFalse(any("waiting" in o for o in outs), outs)
        self.assertLess(time.monotonic() - start, 30)


if __name__ == "__main__":
    unittest.main()
