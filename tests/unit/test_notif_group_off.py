""""Group by app" is off by default, and machines that had the old key (on) start off too:
drift · Notifications' part.json removes `groupByApp`, its defaults.js has `groupApps: false`, and
the settings page's switch writes `groupApps`.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import json
import re
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).parents[2]
sys.path.insert(0, str(ROOT / "bin"))
from drift_lib.registry import registry  # noqa: E402
from drift_lib.settings import declared_migrations, run_migrations  # noqa: E402

PART = ROOT / "parts" / "notifications"


class GroupOff(unittest.TestCase):
    def test_default_off(self):
        text = (PART / "defaults.js").read_text()
        self.assertRegex(text, r"\n\s*groupApps: false,")
        self.assertNotIn("groupByApp", text)

    def test_switch_writes_the_new_key(self):
        text = (PART / "Settings.qml").read_text()
        self.assertTrue(re.search(r'DriftToggle \{[^}]*key: "groupApps"', text), "no switch on groupApps")
        # Its label: part.json `settings`.
        self.assertEqual(json.loads((PART / "part.json").read_text())["settings"]["groupApps"]["label"], "Group by app")

    def test_migration_drops_the_old_key(self):
        store = {"$version": 1, "driftNotifications": {"groupByApp": True, "size": "large"}}
        done = run_migrations(store, declared_migrations(registry()))
        self.assertEqual(store["driftNotifications"], {"size": "large"})
        self.assertTrue(any("groupByApp" in d for d in done), done)
        self.assertEqual(run_migrations(store, declared_migrations(registry())), [], "a second run changes nothing")


if __name__ == "__main__":
    unittest.main()
