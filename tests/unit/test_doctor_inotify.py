"""`drift doctor` warns when the inotify instance limit is too low.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import io
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parents[2] / "bin"))
from drift_lib.doctor import check_inotify  # noqa: E402


def run(value):
    with tempfile.TemporaryDirectory() as d:
        f = Path(d) / "max"
        if value is not None:
            f.write_text(value)
        out = io.StringIO()
        with redirect_stdout(out):
            check_inotify(f)
        return out.getvalue()


class Inotify(unittest.TestCase):
    def test_default_warns(self):
        self.assertIn("WARN", run("128\n"))

    def test_enough_is_ok(self):
        out = run("1024\n")
        self.assertIn("ok", out)
        self.assertNotIn("WARN", out)

    def test_unreadable_is_silent(self):
        self.assertEqual(run(None), "")


if __name__ == "__main__":
    unittest.main()
