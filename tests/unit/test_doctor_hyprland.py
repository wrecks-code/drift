"""`drift doctor` fails on Hyprland config errors and warns outside the tested Hyprland versions.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import io
import sys
import unittest
from contextlib import redirect_stdout
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parents[2] / "bin"))
from drift_lib.doctor import HYPR_TESTED, check_hyprland  # noqa: E402

TESTED = "%d.%d.2" % HYPR_TESTED[0]


def run(errors, version):
    out = io.StringIO()
    with redirect_stdout(out):
        check_hyprland(errors, version)
    return out.getvalue()


class Hyprland(unittest.TestCase):
    def test_no_errors_is_ok(self):
        # What `hyprctl -j configerrors` answers with none: one empty string.
        out = run([""], {"version": TESTED})
        self.assertIn("no config errors", out)
        self.assertNotIn("FAIL", out)
        self.assertNotIn("WARN", out)

    def test_an_error_fails(self):
        # As Hyprland 0.56.2 lists a broken generated file: one entry a line, the cause last.
        path = "/home/u/.config/drift/hypr-settings.lua"
        lines = [f'require("{path}"): error loading module \'{path}\' from file \'{path}\':', f"...{path[-30:]}:2: unexpected symbol near <eof>"]
        out = run(lines + [""], {"version": TESTED})
        self.assertIn("FAIL", out)
        self.assertIn("hypr-settings.lua", out)
        self.assertIn("unexpected symbol near <eof>", out)
        self.assertLess(len(out), 500)

    def test_an_untested_version_warns(self):
        for v in ({"version": "0.55.0"}, {"version": "99.1.0"}, {"tag": "v0.60.0-12-gabc"}):
            self.assertIn("WARN", run([""], v), v)
        for a, b in HYPR_TESTED:
            self.assertNotIn("WARN", run([""], {"tag": f"v{a}.{b}.9-3-gdeadbee"}))

    def test_no_hyprland_says_nothing(self):
        self.assertEqual(run(False, False), "")


if __name__ == "__main__":
    unittest.main()
