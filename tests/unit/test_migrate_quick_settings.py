"""`drift migrate`: Quick Settings' old `cc*` keys move to their new names, with the values
the user picked (the popout's order, its tiles, its drives). Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import io
import json
import re
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path

ROOT = Path(__file__).parents[2]
sys.path.insert(0, str(ROOT / "bin"))
from drift_lib import migrate  # noqa: E402
from drift_lib.registry import registry  # noqa: E402

OLD = {"ccTileOrder": "lock,wifi,bluetooth", "showCcUser": False, "showCcSliders": True, "showCcVolume": True,
       "showCcMic": False, "showCcBrightness": False, "showCcPowerProfile": False, "showCcTiles": True,
       "showCcDrives": True, "ccOrder": "tiles,sliders,user", "ccDisks": '["a","b"]',
       "showTileLock": True, "order": "network,audio"}
NEW = {"tileOrder": ["lock", "wifi", "bluetooth"], "showUser": False, "showSliders": True, "showVolumeSlider": True,
       "showMicSlider": False, "showBrightnessSlider": False, "showPowerProfile": False, "showTiles": True,
       "showDrives": True, "sectionOrder": ["tiles", "sliders", "user"], "drives": ["a", "b"],
       "showTileLock": True, "order": ["network", "audio"]}


class QuickSettingsKeys(unittest.TestCase):
    def test_old_keys_keep_their_values_under_the_new_names(self):
        with tempfile.TemporaryDirectory() as tmp:
            f = Path(tmp) / "settings.json"
            f.write_text(json.dumps({"$version": 1, "driftQuickSettings": OLD}))
            with redirect_stdout(io.StringIO()):
                migrate.key_migrations(registry(), f, Path(tmp) / "versions")
            self.assertEqual(json.loads(f.read_text())["driftQuickSettings"], NEW)

    def test_every_new_key_has_a_default_and_no_old_one_is_left(self):
        text = (ROOT / "parts/quickSettings/defaults.js").read_text()
        keys = set(re.findall(r"^\s+(\w+):", text, re.M))
        self.assertTrue(set(NEW) <= keys, set(NEW) - keys)
        self.assertFalse([k for k in keys if k.startswith("cc") or k.startswith("showCc")])
        self.assertFalse([p.name for p in (ROOT / "parts/quickSettings").iterdir() if p.name.startswith("Cc") or "ControlCentre" in p.name])


if __name__ == "__main__":
    unittest.main()
