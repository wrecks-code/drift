"""A unit off by its start condition is not a failed one, and a unit that starts its Quickshell per
use is not checked for a loaded config. Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).parents[2]
sys.path.insert(0, str(ROOT / "bin"))

from drift_lib.registry import all_parts, off_by_condition, registry, runs_qs, unit_text  # noqa: E402

UNIT = "[Unit]\nConditionEnvironment=HYPRLAND_INSTANCE_SIGNATURE\nConditionPathExists=%h/.config/drift/streaming-on\n[Service]\nExecStart=python3 %h/w.py\n"


class Conditions(unittest.TestCase):
    def test_off_while_the_file_is_missing(self):
        with tempfile.TemporaryDirectory() as home:
            self.assertTrue(off_by_condition(UNIT, home))
            (Path(home) / ".config/drift").mkdir(parents=True)
            (Path(home) / ".config/drift/streaming-on").write_text("")
            self.assertFalse(off_by_condition(UNIT, home), "the condition holds: a stopped unit is reported as before")

    def test_negated_and_none(self):
        with tempfile.TemporaryDirectory() as home:
            self.assertFalse(off_by_condition("ConditionPathExists=!%h/nothing\n", home))
            self.assertTrue(off_by_condition(f"ConditionPathExists=!{home}\n", home))
            self.assertFalse(off_by_condition("[Service]\nExecStart=qs -c bar\n", home))

    def test_runs_qs(self):
        self.assertTrue(runs_qs("[Service]\nExecStart=qs -c bar\n"))
        self.assertTrue(runs_qs("ExecStart=-/usr/local/bin/quickshell -c x\n"))
        self.assertFalse(runs_qs(UNIT))
        self.assertTrue(runs_qs(""), "no unit file: checked as before")

    def test_every_surface_runs_quickshell_itself(self):
        per_use = [p["id"] for p in all_parts(registry()) if p.get("qs") and p.get("service") and not runs_qs(unit_text(p["service"]))]
        self.assertEqual(per_use, [])


if __name__ == "__main__":
    unittest.main()
