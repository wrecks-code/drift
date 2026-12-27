"""`drift install` warns when ~/.local/bin is not on PATH: `drift` is then not found by name.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parents[2] / "bin"))
from drift_lib.install import local_bin_on_path  # noqa: E402


class LocalBin(unittest.TestCase):
    def test_on_path(self):
        self.assertTrue(local_bin_on_path("/usr/bin:/home/u/.local/bin", "/home/u"))
        self.assertTrue(local_bin_on_path("/home/u/.local/bin/:/usr/bin", "/home/u"))

    def test_not_on_path(self):
        self.assertFalse(local_bin_on_path("/usr/local/bin:/usr/bin", "/home/u"))
        self.assertFalse(local_bin_on_path("", "/home/u"))
        self.assertFalse(local_bin_on_path("/home/other/.local/bin", "/home/u"))


if __name__ == "__main__":
    unittest.main()
