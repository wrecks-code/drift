"""`drift doctor` checks that the icon theme finds Drift's own icon (docs/media/logo/drift.svg), and
that the settings app's desktop entry names it.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import configparser
import io
import json
import os
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path

REPO = Path(__file__).parents[2]
sys.path.insert(0, str(REPO / "bin"))
from drift_lib.doctor import ICON, check_icon  # noqa: E402


class Icon(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="drift-icon-")
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.user, self.system = self.root / "user/icons", self.root / "system/icons"

    def put(self, base, size, target=None):
        f = base / "hicolor" / size / "apps/drift.svg"
        f.parent.mkdir(parents=True, exist_ok=True)
        if target:
            os.symlink(target, f)
        else:
            f.write_text("<svg/>")

    def run_check(self):
        out = io.StringIO()
        with redirect_stdout(out):
            check_icon([self.user, self.system])
        return out.getvalue()

    def test_missing_fails(self):
        self.assertIn("FAIL", self.run_check())

    def test_linked_from_repo_is_ok(self):
        self.put(self.user, "scalable", ICON)
        out = self.run_check()
        self.assertIn("ok", out)
        self.assertNotIn("WARN", out)

    def test_another_icon_first_warns(self):
        self.put(self.user, "48x48")
        self.put(self.system, "scalable", ICON)
        self.assertIn("WARN", self.run_check())

    def test_installed_by_core_and_named_by_settings_entry(self):
        style = json.loads((REPO / "parts/style/part.json").read_text())
        self.assertEqual(style["files"]["docs/media/logo/drift.svg"], ".local/share/icons/hicolor/scalable/apps/drift.svg")
        settings = json.loads((REPO / "parts/settings/part.json").read_text())
        self.assertIn("parts/settings/drift-settings.desktop", settings["files"])
        entry = configparser.ConfigParser(interpolation=None)
        entry.read(REPO / "parts/settings/drift-settings.desktop")
        e = entry["Desktop Entry"]
        self.assertEqual(e["Icon"], "drift")
        self.assertEqual(e["StartupWMClass"], "drift-settings")  # the settings window's app id


if __name__ == "__main__":
    unittest.main()
