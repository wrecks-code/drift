"""`drift doctor` warns about outputs without a picture.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import io
import sys
import unittest
from contextlib import redirect_stdout
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parents[2] / "bin"))
from drift_lib.doctor import check_wallpaper  # noqa: E402


def run(query):
    out = io.StringIO()
    with redirect_stdout(out):
        check_wallpaper(query)
    return out.getvalue()


class Wallpaper(unittest.TestCase):
    def test_black_output_warns(self):
        out = run(": eDP-1: 10x10, scale: 1, currently displaying: image: /a.png\n: DP-4: 10x10, scale: 1, currently displaying: color: 000000\n")
        self.assertIn("WARN", out)
        self.assertIn("DP-4", out)
        self.assertNotIn("eDP-1", out)

    def test_all_showing_is_quiet(self):
        self.assertEqual(run(": eDP-1: 10x10, scale: 1, currently displaying: image: /a.png\n"), "")
