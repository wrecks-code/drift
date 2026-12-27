"""drift · Launcher and Empty Workspace after the settings audit: four result switches instead
of five count sliders, one size, the shared darkening. The real parts' migrations on a fixture
settings.json, and the switches on the page and in the surface.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import re
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).parents[2]
sys.path.insert(0, str(ROOT / "bin"))
from drift_lib.registry import registry  # noqa: E402
from drift_lib.settings import declared_migrations, read_defaults, run_migrations  # noqa: E402

SWITCHES = {"windowResults": "windows", "settingsResults": "settingsPages", "fileResults": "files", "recentResults": "recent"}


def migrated(store):
    run_migrations(store, declared_migrations(registry()))
    return store


class Switches(unittest.TestCase):
    def test_a_count_becomes_a_switch(self):
        s = migrated({"driftLauncher": {"windowResults": 0, "settingsResults": 3, "fileResults": "0", "recentResults": 15}})
        self.assertEqual(s["driftLauncher"], {"windows": False, "settingsPages": True, "files": False, "recent": True})
        # A count past the old slider's top is a switch too, not a number left behind.
        s = migrated({"driftLauncher": {"windowResults": 20, "settingsResults": "12", "fileResults": True, "recentResults": "lots"}})
        self.assertEqual(s["driftLauncher"], {"windows": True, "settingsPages": True, "files": True, "recent": "lots"})

    def test_every_count_the_slider_allowed(self):
        tops = {"windowResults": 10, "settingsResults": 8, "fileResults": 10, "recentResults": 15}
        for old, top in tops.items():
            for n in range(top + 1):
                s = migrated({"driftLauncher": {old: n}})
                self.assertIs(s["driftLauncher"][SWITCHES[old]], n > 0, f"{old} {n}")

    def test_apps_have_no_switch(self):
        s = migrated({"driftLauncher": {"appResults": 8, "calculator": False}})
        self.assertEqual(s["driftLauncher"], {"calculator": False})

    def test_page_and_surface(self):
        d = read_defaults(ROOT / "parts/launcher/defaults.js")[0]
        page = (ROOT / "parts/launcher/Settings.qml").read_text()
        config = (ROOT / "surfaces/launcher/Config.qml").read_text()
        for key in SWITCHES.values():
            self.assertIs(d[key], True, key)
            self.assertRegex(page, r'DriftToggle \{ page: page; key: "%s"' % key)
            self.assertRegex(config, r"conf\.%s \? \d+ : 0" % key)
        self.assertNotIn("appResults", d)


class FavouriteTiles(unittest.TestCase):
    """The place (favoritesStyle) and the tile frame (favoritesTiles) are two settings."""

    def test_today_s_look_is_kept(self):
        for place, tiles in {"off": False, "above": False, "inside": False, "below": True}.items():
            s = migrated({"driftLauncher": {"favoritesStyle": place}})
            self.assertEqual(s["driftLauncher"], {"favoritesStyle": place, "favoritesTiles": tiles}, place)

    def test_nothing_stored_means_the_default(self):
        s = migrated({"driftLauncher": {"calculator": False}})
        self.assertEqual(s["driftLauncher"], {"calculator": False})

    def test_a_set_choice_is_left_alone(self):
        s = migrated({"driftLauncher": {"favoritesStyle": "below", "favoritesTiles": False}})
        self.assertEqual(s["driftLauncher"], {"favoritesStyle": "below", "favoritesTiles": False})

    def test_second_run_changes_nothing(self):
        s = migrated({"driftLauncher": {"favoritesStyle": "below"}})
        self.assertEqual(run_migrations(s, declared_migrations(registry())), [])

    def test_page_and_surface(self):
        d = read_defaults(ROOT / "parts/launcher/defaults.js")[0]
        self.assertIs(d["favoritesTiles"], False)
        page = (ROOT / "parts/launcher/Settings.qml").read_text()
        self.assertRegex(page, r'DriftToggle \{ page: page; key: "favoritesTiles"')
        window = (ROOT / "surfaces/launcher/Card.qml").read_text()
        self.assertEqual(window.count("Config.conf.favoritesTiles"), 3, "one frame for each of the three places")


class Removed(unittest.TestCase):
    def test_launcher_fine_tuning_goes(self):
        s = migrated({"driftLauncher": {"favoriteSize": 64, "panelWidth": 900, "topOffset": 30, "zoom": 100, "scale": 120}})
        self.assertEqual(s["driftLauncher"], {"size": "large"})

    def test_landing_keys_go(self):
        s = migrated({"driftLanding": {"cardSize": 120, "windowsPerSide": 6, "restOpacity": 50, "darken": 40, "order": "recent"}})
        self.assertEqual(s["driftLanding"], {"order": "recent"})

    def test_nothing_left_reads_them(self):
        gone = {"launcher": ["favoriteSize", "panelWidth", "topOffset", "zoom", "dim", "appResults", *SWITCHES],
                "landing": ["cardSize", "windowsPerSide", "restOpacity", "darken"]}
        for part, keys in gone.items():
            d = read_defaults(ROOT / f"parts/{part}/defaults.js")[0]
            page = (ROOT / f"parts/{part}/Settings.qml").read_text()
            for k in keys:
                self.assertNotIn(k, d)
                self.assertNotIn(f'"{k}"', page)


class Darken(unittest.TestCase):
    def test_the_launchers_value_carries_over(self):
        s = migrated({"driftLauncher": {"dim": 30}})
        self.assertEqual(s, {"driftStyle": {"dim": 30}})

    def test_a_set_shared_value_is_kept(self):
        s = migrated({"driftLauncher": {"dim": 30, "scale": 90}, "driftStyle": {"dim": 45}})
        self.assertEqual(s, {"driftLauncher": {"size": "small"}, "driftStyle": {"dim": 45}})

    def test_surface_reads_the_shared_one(self):
        config = (ROOT / "surfaces/launcher/Config.qml").read_text()
        self.assertIn("readonly property real dim: DriftSettings.dim", config)
        self.assertFalse(re.search(r"landingConf\.darken|conf\.dim", config))

    def test_second_run_changes_nothing(self):
        s = migrated({"driftLauncher": {"windowResults": 0, "dim": 30}, "driftLanding": {"darken": 10}})
        self.assertEqual(run_migrations(s, declared_migrations(registry())), [])


if __name__ == "__main__":
    unittest.main()
