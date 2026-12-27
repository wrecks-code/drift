"""Settings keys say their unit, and a name says what the key holds. `drift migrate` renames
the old keys of real parts (part.json `migrations`); each rename has its case here, and the old key
is read nowhere any more. The naming rule: docs/STANDARDS-SETTINGS.md → Naming settings keys.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import copy
import re
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).parents[2]
sys.path.insert(0, str(ROOT / "bin"))
from drift_lib import lint  # noqa: E402
from drift_lib.registry import registry  # noqa: E402
from drift_lib.settings import declared_migrations, run_migrations  # noqa: E402

STEPS = declared_migrations(registry())

# (store, old key, old value, new key, new value)
RENAMES = [
    ("driftMedia", "pausedHold", 5, "pausedHoldMinutes", 5),
    ("driftNotifications", "timeoutNormal", 8, "timeoutNormalSeconds", 8),
    ("driftNotifications", "timeoutCritical", 0, "timeoutCriticalSeconds", 0),
    ("driftNotifications", "timeLeft", "tint", "timerStyle", "tint"),
    ("driftOsd", "seconds", 2.5, "staySeconds", 2.5),
    ("driftWallpaper", "rotateInterval", 900, "rotateIntervalSeconds", 900),
    ("driftInput", "repeatDelay", 300, "repeatDelayMs", 300),
    ("driftOverview", "openOn", "pointer", "monitors", "focused"),
    ("driftOverview", "openOn", "all", "monitors", "all"),
]


def migrated(store):
    store = copy.deepcopy(store)
    run_migrations(store, STEPS)
    return store


class Renames(unittest.TestCase):
    def test_each_old_key_becomes_the_new_one(self):
        for sid, old, ov, new, nv in RENAMES:
            with self.subTest(key=f"{sid}.{old}={ov!r}"):
                s = migrated({"$version": 1, sid: {old: ov}})
                self.assertEqual(s[sid], {new: nv})

    def test_a_new_key_already_set_wins(self):
        s = migrated({"$version": 1, "driftOsd": {"seconds": 3, "staySeconds": 1}})
        self.assertEqual(s["driftOsd"], {"staySeconds": 1})

    def test_running_twice_changes_nothing(self):
        once = migrated({"$version": 1, "driftInput": {"repeatDelay": 250}})
        self.assertEqual(migrated(once), once)

    def test_the_new_keys_have_defaults(self):
        for sid, _old, _ov, new, _nv in RENAMES:
            part = sid[len("drift"):]
            part = part[0].lower() + part[1:]
            text = (ROOT / "parts" / part / "defaults.js").read_text()
            with self.subTest(key=f"{sid}.{new}"):
                self.assertRegex(text, rf"\n    {new}: ")

    def test_old_keys_are_read_nowhere(self):
        old = {"pausedHold", "timeoutNormal", "timeoutCritical", "rotateInterval", "repeatDelay", "openOn"}
        files = [f for g in ("parts/**/*.qml", "parts/**/*.js", "parts/**/*.py", "surfaces/**/*.qml", "bin/drift_lib/*.py")
                 for f in ROOT.glob(g) if not f.is_symlink()]
        for f in files:
            text = f.read_text()
            for key in old:
                with self.subTest(file=str(f.relative_to(ROOT)), key=key):
                    # As a setting: conf.<key>, "<key>" or a defaults line (Launcher's openOn() is a function).
                    self.assertIsNone(re.search(rf'conf\.{key}\b|"{key}"|^\s*{key}:', text, re.M))
        # The helpers in bin/ (drift-wallpaper reads the wallpaper's keys itself).
        for f in sorted(ROOT.glob("bin/drift-*")):
            text = f.read_text(errors="replace")
            for key in old:
                with self.subTest(file=str(f.relative_to(ROOT)), key=key):
                    self.assertIsNone(re.search(rf"\b{key}\b", text))

    def test_overview_shows_the_kits_monitor_row(self):
        text = (ROOT / "parts/overview/Settings.qml").read_text()
        self.assertRegex(text, r'DriftMonitors \{[^}]*key: "monitors"[^}]*modes: \["focused", "all"\]')


class TimeKeyLint(unittest.TestCase):
    def problems(self, text):
        return [(k, suf) for _line, k, suf in lint.time_key_problems(text)]

    def test_declared(self):
        """A unit or option labels in part.json `settings` say the time as well."""
        self.assertEqual(lint.declared_time_problems({
            "fade": {"options": [{"value": 15, "label": "15 min"}, {"value": 30, "label": "30 min"}]},
            "fadeMinutes": {"options": [{"value": 15, "label": "15 min"}]},
            "delay": {"min": 0, "max": 900, "unit": "ms"},
            "gaps": {"min": 0, "max": 40, "unit": "px"}}), [("fade", "Minutes"), ("delay", "Ms")])

    def test_slider_unit(self):
        self.assertEqual(self.problems('DriftSlider { page: page; key: "repeatDelay"; unit: "ms" }'), [("repeatDelay", "Ms")])
        self.assertEqual(self.problems('DriftSlider { page: page; key: "repeatDelayMs"; unit: "ms" }'), [])
        self.assertEqual(self.problems('DriftSlider { page: page; key: "cardSize"; unit: "%" }'), [])

    def test_segment_labels_against_values(self):
        minutes = 'DriftSegments { key: "pausedHold"; options: [{ label: "Off", value: 0 }, { label: "1 min", value: 1 }, { label: "5 min", value: 5 }] }'
        self.assertEqual(self.problems(minutes), [("pausedHold", "Minutes")])
        # "5 min" stored as 300: seconds.
        seconds = 'DriftSegments { key: "rotateInterval"; options: [{ label: "5 min", value: 300 }, { label: "1 h", value: 3600 }] }'
        self.assertEqual(self.problems(seconds), [("rotateInterval", "Seconds")])
        self.assertEqual(self.problems(seconds.replace('"rotateInterval"', '"rotateIntervalSeconds"')), [])

    def test_options_from_a_page_property(self):
        text = ('readonly property var times: [{ label: "3 s", value: 3 }, { label: "Until closed", value: 0 }]\n'
                'DriftSegments { page: page; key: "timeoutNormal"; options: page.times }\n'
                'DriftSegments { page: page; key: "timeoutCriticalSeconds"; options: page.times.slice(1) }')
        self.assertEqual(self.problems(text), [("timeoutNormal", "Seconds")])

    def test_not_a_time(self):
        self.assertEqual(self.problems('DriftSegments { key: "position"; options: [{ label: "Top", value: "top" }] }'), [])


if __name__ == "__main__":
    unittest.main()
