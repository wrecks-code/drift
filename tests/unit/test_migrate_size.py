"""Every panel's Size is Small / Normal / Large under the key `size`. `drift migrate` turns
the old percent sliders (Launcher and Notifications `scale`) into the nearest
step, through a migration step's `nearest` (bin/drift_lib/settings.py).
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import copy
import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).parents[2]
sys.path.insert(0, str(ROOT / "bin"))
from drift_lib.registry import registry  # noqa: E402
from drift_lib.settings import declared_migrations, map_value, migration_shape, run_migrations  # noqa: E402

STEPS = declared_migrations(registry())


def migrated(store):
    store = copy.deepcopy(store)
    run_migrations(store, STEPS)
    return store


class Nearest(unittest.TestCase):
    def test_a_number_takes_the_nearest_step(self):
        near = {"small": 85, "normal": 100, "large": 120}
        self.assertEqual([map_value(v, None, near) for v in (70, 90, 93, 100, 105, 111, 160)],
                         ["small", "small", "normal", "normal", "normal", "large", "large"])
        # A number stored as text counts; a name or a switch stays as it is.
        self.assertEqual(map_value("125", None, near), "large")
        self.assertEqual(map_value("normal", None, near), "normal")
        self.assertIs(map_value(True, None, near), True)

    def test_the_shape(self):
        p = {"id": "x", "store": "driftX"}
        self.assertEqual(migration_shape({"from": "scale", "to": "size", "nearest": {"small": 85}}, p), "")
        self.assertNotEqual(migration_shape({"from": "scale", "nearest": {"small": 85}}, p), "")
        self.assertIn("nearest", migration_shape({"from": "scale", "to": "size", "nearest": {"small": "85"}}, p))
        self.assertIn("nearest", migration_shape({"from": "scale", "to": "size", "nearest": {}}, p))


class Panels(unittest.TestCase):
    def test_launcher_and_notifications_scale_becomes_size(self):
        s = migrated({"driftLauncher": {"scale": 130}, "driftNotifications": {"scale": 75, "timeoutNormal": 8}})
        self.assertEqual(s, {"driftLauncher": {"size": "large"}, "driftNotifications": {"size": "small", "timeoutNormalSeconds": 8}})

    def test_a_second_run_changes_nothing(self):
        once = migrated({"driftLauncher": {"scale": 100}, "driftNotifications": {"scale": 125}})
        self.assertEqual(migrated(once), once)

    def test_three_pages_have_the_same_row(self):
        # One row in the kit, the key at the call.
        row = 'DriftSizeRow { page: page; key: "size" }'
        for part in ("launcher", "notifications", "osd"):
            self.assertIn(row, (ROOT / "parts" / part / "Settings.qml").read_text(), part)
            self.assertNotIn('DriftSlider { page: page; key: "scale"', (ROOT / "parts" / part / "Settings.qml").read_text(), part)


class DriftMigrate(unittest.TestCase):
    def test_drift_migrate_turns_a_stored_scale_into_a_size(self):
        with tempfile.TemporaryDirectory(prefix="drift-migrate-size-") as home:
            file = Path(home) / ".config/drift/settings.json"
            file.parent.mkdir(parents=True)
            file.write_text(json.dumps({"driftNotifications": {"scale": 125}, "driftLauncher": {"scale": 100}}))
            r = subprocess.run([sys.executable, str(ROOT / "bin/drift"), "migrate"], env={"HOME": home, "PATH": "/usr/bin:/bin"},
                               capture_output=True, text=True)
            self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
            have = json.loads(file.read_text())
            self.assertEqual(have["driftNotifications"], {"size": "large"})
            self.assertEqual(have["driftLauncher"], {"size": "normal"})


if __name__ == "__main__":
    unittest.main()
