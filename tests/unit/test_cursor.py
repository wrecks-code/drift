"""The cursor in Settings → Keyboard & Mouse: both env pairs in input-settings.lua, and `drift doctor`
warning about a theme that is not installed.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import io
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path

BIN = Path(__file__).parents[2] / "bin"
sys.path.insert(0, str(BIN))
from drift_lib import doctor  # noqa: E402
from drift_lib.apply import load, read_defaults, values  # noqa: E402

PART = Path(__file__).parents[2] / "parts/input"
inp = load("drift_apply_input_test", PART / "apply.py")
DEFAULTS, _ = read_defaults(PART / "defaults.js")


def lua(v):
    return '"%s"' % v if isinstance(v, str) else str(v).lower()


def generated(stored):
    c = values("driftInput", inp.LIMITS, stored, DEFAULTS)
    return inp.generate(c, lambda v: lua(v) if not isinstance(v, dict) else "{}")


class Generated(unittest.TestCase):
    def test_hyprland_and_apps_get_the_same_cursor(self):
        out = generated({"cursorTheme": "Adwaita", "cursorSize": 32})
        for name, v in (("XCURSOR_THEME", "Adwaita"), ("XCURSOR_SIZE", "32"), ("HYPRCURSOR_THEME", "Adwaita"), ("HYPRCURSOR_SIZE", "32")):
            self.assertIn(f'hl.env("{name}", "{v}", true)\n', out)

    def test_the_default_is_written_too(self):
        out = generated({})
        self.assertIn('hl.env("HYPRCURSOR_THEME", "Bibata-Modern-Ice", true)', out)
        self.assertIn('hl.env("HYPRCURSOR_SIZE", "28", true)', out)


class Missing(unittest.TestCase):
    def test_theme_found_by_its_cursors_folder(self):
        with tempfile.TemporaryDirectory() as d:
            (Path(d) / "Bibata-Modern-Ice/cursors").mkdir(parents=True)
            (Path(d) / "IconsOnly").mkdir()
            self.assertFalse(inp.theme_missing("Bibata-Modern-Ice", [d]))
            self.assertTrue(inp.theme_missing("IconsOnly", [d]), "an icon theme without cursors is not a cursor theme")
            self.assertTrue(inp.theme_missing("Bibata-Jaroo", [d]))

    def test_doctor_warns_with_the_package(self):
        with tempfile.TemporaryDirectory() as d:
            out = io.StringIO()
            with redirect_stdout(out):
                doctor.check_cursor_theme({}, [d])
            self.assertIn("WARN", out.getvalue())
            self.assertIn("bibata-cursor-theme", out.getvalue())
            (Path(d) / "Bibata-Modern-Ice/cursors").mkdir(parents=True)
            out = io.StringIO()
            with redirect_stdout(out):
                doctor.check_cursor_theme({}, [d])
            self.assertEqual(out.getvalue(), "")


if __name__ == "__main__":
    unittest.main()
