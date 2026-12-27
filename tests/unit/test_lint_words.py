"""The words rules (bin/drift_lib/lint.py): old page and part names fail,
and part.json's `what` is one plain line for the user. Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import json
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).parents[2]
sys.path.insert(0, str(ROOT / "bin"))
from drift_lib import lint  # noqa: E402


class OldWords(unittest.TestCase):
    def test_old_names_are_found(self):
        for line in ["// The control centre's power page", "a control-centre tile", "Control-center tile for",
                     "do not edit: drift · Style (driftStyle)", "drift · Idle's two lid settings",
                     "-- (Settings → Hyprland)", "(Settings → Drift shows it)", "Settings → Style → Panel opacity",
                     "DS.read(DriftSettings.plugin(\"driftBar\"), D.defaults)", "DriftSettings.plugins.driftStyle"]:
            self.assertTrue(lint.OLD_WORDS.search(line), line)

    def test_old_quick_settings_names_are_found(self):
        for line in ["ControlCentre { id: cc }", "CcTile {", "page.v(\"showCcTiles\")", "conf.ccOrder", "ccDisks: \"\""]:
            self.assertTrue(lint.OLD_NAMES.search(line), line)
        for line in ["Popout { id: cc }", "Tile {", "conf.sectionOrder", "cc.opt(\"showTiles\")", "accent: x"]:
            self.assertFalse(lint.OLD_NAMES.search(line), line)

    def test_current_names_pass(self):
        for line in ["Quick Settings' power page", "drift · Appearance", "Settings → Windows", "Settings → Updates",
                     "Settings → Screen & Sleep", "ControlCentre { id: cc }", "ccTiles: []", "drift · Styled",
                     "DriftSettings.store(\"driftBar\")", "a VPN plugin's dialog"]:
            self.assertFalse(lint.OLD_WORDS.search(line), line)


class What(unittest.TestCase):
    def test_technical_lines_are_found(self):
        for what in ["drift apply writes them to ~/.config/drift/hypr-settings.lua", "(settings id driftIdle)",
                     "hypr/drift/lid.lua acts", "a prompt (drift-bt-agent)", "right-click, `drift settings`"]:
            self.assertTrue(lint.WHAT_TECHNICAL.search(what), what)

    def test_every_part_says_what_it_is_for_the_user(self):
        for f in sorted((ROOT / "parts").glob("*/part.json")):
            what = json.loads(f.read_text())["what"]
            self.assertFalse(lint.WHAT_TECHNICAL.search(what), f)
            self.assertLessEqual(len(what), lint.WHAT_MAX, f)

    def test_night_light_says_what_it_does(self):
        what = json.loads((ROOT / "parts/nightLight/part.json").read_text())["what"]
        self.assertIn("night", what)
        self.assertNotIn("tile", what.lower())


if __name__ == "__main__":
    unittest.main()
