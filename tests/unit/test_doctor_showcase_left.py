"""`drift doctor` warns when the showcase left more than a few work folders in /tmp.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import io
import os
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parents[2] / "bin"))
from drift_lib.doctor import SHOWCASE_LEFT, check_showcase_left  # noqa: E402


def run(n, uid=None):
    with tempfile.TemporaryDirectory() as d:
        for i in range(n):
            (Path(d) / f"ds.abc{i:03d}").mkdir()
            (Path(d) / f"ds.abc{i:03d}" / "photo").write_bytes(b"x" * 2**20)
        (Path(d) / "ds.notours").mkdir()
        out = io.StringIO()
        with redirect_stdout(out):
            check_showcase_left(Path(d), os.getuid() if uid is None else uid)
        return out.getvalue()


class ShowcaseLeft(unittest.TestCase):
    def test_a_few_are_quiet(self):
        self.assertEqual(run(SHOWCASE_LEFT), "")

    def test_more_warns_with_their_size(self):
        out = run(SHOWCASE_LEFT + 2)
        self.assertIn("WARN", out)
        self.assertIn(f"{SHOWCASE_LEFT + 2} showcase folders", out)
        self.assertIn(f"({SHOWCASE_LEFT + 2} MB", out)

    def test_another_users_are_not_counted(self):
        self.assertEqual(run(SHOWCASE_LEFT + 2, uid=os.getuid() + 1), "")


if __name__ == "__main__":
    unittest.main()
