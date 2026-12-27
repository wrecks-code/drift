"""`drift doctor` checks greetd's login commands.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import io
import os
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parents[2] / "bin"))
from drift_lib import common  # noqa: E402
from drift_lib.doctor import check_greetd, greetd_programs  # noqa: E402


def run(toml):
    with tempfile.TemporaryDirectory() as d:
        f = Path(d) / "config.toml"
        f.write_text(toml)
        os.environ["DRIFT_SEARCH_PATH"] = "/usr/bin"
        out = io.StringIO()
        with redirect_stdout(out):
            check_greetd(f)
        return out.getvalue()


class Greetd(unittest.TestCase):
    def test_programs(self):
        self.assertEqual(greetd_programs("tuigreet --remember --cmd 'start-hyprland-drift --x'"), ["tuigreet", "start-hyprland-drift"])
        self.assertEqual(greetd_programs("env XDG_SESSION_TYPE=wayland /usr/bin/sh"), ["/usr/bin/sh"])

    def test_good_config(self):
        out = run('[default_session]\ncommand = "sh"\nuser = "greeter"\n[initial_session]\ncommand = "env A=1 sh"\nuser = "x"\n')
        self.assertIn("ok", out)
        self.assertNotIn("FAIL", out)

    def test_missing_program_fails(self):
        self.assertIn("FAIL", run('[default_session]\ncommand = "nonexistent-greeter-xyz"\n'))

    def test_broken_toml_fails(self):
        self.assertIn("FAIL", run("[default_session\n"))

    def test_no_default_fails(self):
        self.assertIn("FAIL", run('[terminal]\nvt = 1\n'))

    def tearDown(self):
        common.fails = 0


if __name__ == "__main__":
    unittest.main()
