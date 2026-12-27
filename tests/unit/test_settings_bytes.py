"""settings.json is the same bytes whoever writes it: Python's write_settings and the
settings app (kit/qs/DriftSettings.qml: JSON.stringify(…, null, 2), raw UTF-8), so a value with
an umlaut does not change its spelling with the writer, and the drive picks are a list.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parents[2] / "bin"))
from drift_lib.helpers import as_list  # noqa: E402
from drift_lib.settings import write_settings  # noqa: E402

STORE = {"driftWifi": {"pinned": ["Café Müller", "Zürich ✓"], "count": 3, "on": True},
         "driftDiskSpace": {"drives": [{"id": "nvme0n1p2", "name": "Système"}]}, "driftEmpty": {}}

# What DriftSettings.flush writes for the same store.
QML_WRITE = 'const s = JSON.parse(process.argv[1]); process.stdout.write(JSON.stringify(Object.assign({"$version": 1}, s), null, 2) + "\\n")'


class SameBytes(unittest.TestCase):
    def test_python_writes_what_qml_writes(self):
        qml = subprocess.run(["node", "-e", QML_WRITE, json.dumps(STORE)], capture_output=True, check=True).stdout
        with tempfile.TemporaryDirectory() as tmp:
            f = Path(tmp) / "settings.json"
            write_settings(STORE, f, Path(tmp) / "versions")
            self.assertEqual(f.read_bytes(), qml)
            self.assertIn("Café Müller".encode(), f.read_bytes())

    def test_drives_default_is_a_list(self):
        root = Path(__file__).parents[2]
        for part in ("diskSpace", "quickSettings"):
            self.assertIn("    drives: [],\n", (root / "parts" / part / "defaults.js").read_text())
        # Older text reads as the same list.
        self.assertEqual(as_list('[{"id": "a"}]'), [{"id": "a"}])


if __name__ == "__main__":
    unittest.main()
