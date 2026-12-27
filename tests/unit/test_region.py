"""drift · Region & Location: the location, °C / °F and the public holidays move out of
Weather & Moon, Night Light, Date and driftServices into driftRegion, and an older store
keeps its holidays and units; drift-night-light reads the same place.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import copy
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).parents[2]
sys.path.insert(0, str(REPO / "bin"))
from drift_lib.registry import read_defaults, registry  # noqa: E402
from drift_lib.settings import declared_migrations, part_keys, run_migrations, run_pins  # noqa: E402

# An older store: Night Light on its default (no key set), the holidays of one German state.
OLDER = {"$version": 1, "driftServices": {"appIdSubstitutions": [{"pattern": "Spotify", "replacement": "spotify", "type": "exact"}]},
          "driftWeatherMoon": {}, "driftNightLight": {}, "driftDate": {"holidays": "TH", "muted": False}, "driftTime": {}}


def migrated(store):
    """`drift migrate`: the parts' declared steps."""
    store = copy.deepcopy(store)
    run_migrations(store, declared_migrations(registry()))
    return store


def night_light_args(store):
    """The wlsunset arguments drift-night-light derives from `store`, offline."""
    with tempfile.TemporaryDirectory() as home:
        (Path(home) / "drift").mkdir()
        (Path(home) / "drift/settings.json").write_text(json.dumps(store))
        env = dict(os.environ, XDG_CONFIG_HOME=home, XDG_STATE_HOME=home + "/state", XDG_CACHE_HOME=home + "/cache", DRIFT_OFFLINE="1")
        out = subprocess.run([str(REPO / "parts/nightLight/drift-night-light"), "--print"], env=env, capture_output=True, text=True, timeout=20)
        return out.stdout.split()


def flag(args, name):
    return args[args.index(name) + 1] if name in args else None


class OlderStore(unittest.TestCase):
    def setUp(self):
        self.new = migrated(OLDER)

    def test_the_holidays_region_survives(self):
        self.assertEqual(self.new["driftDate"], {"muted": False})
        self.assertEqual(self.new["driftRegion"]["holidays"], "DE-TH")

    def test_the_other_settings_stay_as_they_were(self):
        self.assertEqual(self.new["driftServices"], OLDER["driftServices"])
        self.assertEqual({k: v for k, v in self.new.items() if k not in ("driftRegion", "driftDate")},
                         {k: v for k, v in OLDER.items() if k not in ("driftRegion", "driftDate")})

    def test_a_second_run_changes_nothing(self):
        self.assertEqual(migrated(self.new), self.new)



class Moves(unittest.TestCase):
    def test_weather_and_moons_own_location_wins(self):
        store = {"driftWeatherMoon": {"latitude": "52.5", "longitude": "13.4", "elevation": "34", "issLeadMinutes": 20},
                 "driftNightLight": {"latitude": 41.9, "longitude": 12.5, "dayTemp": 6000, "nightTemp": 3000}}
        new = migrated(store)
        self.assertEqual(new["driftRegion"], {"latitude": "52.5", "longitude": "13.4", "elevation": "34"})
        self.assertEqual(new["driftNightLight"], {"nightTemp": 3000})
        self.assertNotIn("driftWeatherMoon", new)

    def test_night_lights_location_without_another(self):
        new = migrated({"driftNightLight": {"latitude": 41.9, "longitude": 12.5}})
        self.assertEqual(new["driftRegion"], {"latitude": 41.9, "longitude": 12.5})
        self.assertEqual(flag(night_light_args(new), "-l"), "41.9")

    def test_automatic_location_stays_automatic(self):
        new = migrated({"driftServices": {"useAutoLocation": True, "appIdSubstitutions": []}})
        self.assertNotIn("driftRegion", new)
        self.assertEqual(new["driftServices"], {"appIdSubstitutions": []})

    def test_services_keys_go_to_their_pages(self):
        new = migrated({"driftServices": {"useFahrenheit": True, "audioShowStreamDevices": True, "batteryLowThreshold": 15}})
        self.assertEqual(new["driftRegion"], {"fahrenheit": True})
        self.assertEqual(new["driftPower"], {"batteryLowThreshold": 15})
        self.assertNotIn("driftServices", new)

    def test_drift_services_keeps_only_the_substitutions(self):
        self.assertEqual(part_keys(registry())["driftServices"], {"appIdSubstitutions"})


class NightLight(unittest.TestCase):
    def test_no_location_known_means_the_fixed_times(self):
        args = night_light_args({})
        self.assertEqual(args, ["-t", "2700", "-T", "6500", "-s", "21:00", "-S", "07:00", "-d", "3600"])

    def test_an_older_install_keeps_the_lookup_and_a_new_one_starts_without(self):
        steps = declared_migrations(registry())
        for old in ({}, {"driftRegion": {"latitude": "12.5", "longitude": "34.25"}}):
            store = copy.deepcopy(old)
            run_pins(store, steps, set())
            self.assertIs(store["driftRegion"]["autoLocation"], True)
        self.assertIs(read_defaults(REPO / "parts/region/defaults.js")[0]["autoLocation"], False)

    def test_on_holds_the_night_colour(self):
        with tempfile.TemporaryDirectory() as home:
            (Path(home) / "drift").mkdir()
            (Path(home) / "drift/settings.json").write_text(json.dumps({"driftRegion": {"latitude": "41.7", "longitude": "12.5"}}))
            (Path(home) / "state/drift/nightLight").mkdir(parents=True)
            (Path(home) / "state/drift/nightLight/on").touch()
            env = dict(os.environ, XDG_CONFIG_HOME=home, XDG_STATE_HOME=home + "/state", XDG_CACHE_HOME=home + "/cache", DRIFT_OFFLINE="1")
            out = subprocess.run([str(REPO / "parts/nightLight/drift-night-light"), "--print"], env=env, capture_output=True, text=True, timeout=20).stdout
        self.assertEqual(out.split(), ["-t", "2700", "-T", "2701", "-l", "41.7", "-L", "12.5"])


if __name__ == "__main__":
    unittest.main()
