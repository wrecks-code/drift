"""When each key last changed: `drift settings stamp` dates the keys of settings.json that
differ from what it saw last (set, changed, removed) to the file's modification time; a machine's
first stamp dates every key 0; a Python write (`drift settings set`) stamps on its own.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

BIN = Path(__file__).parents[2] / "bin"
sys.path.insert(0, str(BIN))
from drift_lib.settings import changed_file, date_changes, same  # noqa: E402


class Changed(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.file = Path(self.tmp.name) / "settings.json"

    def write(self, store, mtime):
        self.file.write_text(json.dumps({"$version": 1, **store}))
        os.utime(self.file, (mtime, mtime))

    def test_dates_what_changed(self):
        self.assertIsNone(date_changes(self.file))
        self.write({"driftHypr": {"gapsOut": 13, "gapsIn": 4}}, 1000)
        self.assertEqual(date_changes(self.file), {"driftHypr.gapsOut": 0, "driftHypr.gapsIn": 0})
        self.write({"driftHypr": {"gapsOut": 14, "gapsIn": 4}, "driftTime": {"showSeconds": True}}, 2000)
        self.assertEqual(date_changes(self.file), {"driftHypr.gapsOut": 2000, "driftHypr.gapsIn": 0, "driftTime.showSeconds": 2000})
        # Nothing new: nothing dated again, even with a newer file.
        os.utime(self.file, (3000, 3000))
        self.assertEqual(date_changes(self.file)["driftHypr.gapsOut"], 2000)
        # A key removed (back to its default) is a change too.
        self.write({"driftHypr": {"gapsOut": 14}, "driftTime": {"showSeconds": True}}, 4000)
        self.assertEqual(date_changes(self.file)["driftHypr.gapsIn"], 4000)
        self.assertTrue(changed_file(self.file).is_file())

    def test_broken_file_dates_nothing(self):
        self.write({"driftHypr": {"gapsOut": 13}}, 1000)
        date_changes(self.file)
        self.file.write_text("{ nope")
        self.assertIsNone(date_changes(self.file))
        self.assertEqual(json.loads(changed_file(self.file).read_text())["seen"], {"driftHypr.gapsOut": 13})

    def test_true_is_not_one(self):
        self.assertFalse(same(True, 1))
        self.assertTrue(same(1, 1.0))
        self.assertTrue(same({"a": [1, 2]}, {"a": [1, 2]}))

    def test_a_python_write_stamps(self):
        drift = [str(BIN / "drift"), "settings"]
        subprocess.run(drift + ["set", "--file", str(self.file), "driftHypr", "gapsOut", "13"], capture_output=True, timeout=60, check=True)
        subprocess.run(drift + ["set", "--file", str(self.file), "driftHypr", "gapsIn", "4"], capture_output=True, timeout=60, check=True)
        out = subprocess.run(drift + ["stamp", "--file", str(self.file), "--json"], capture_output=True, text=True, timeout=60, check=True).stdout
        at = json.loads(out)
        self.assertEqual(at["driftHypr.gapsOut"], 0)
        self.assertGreater(at["driftHypr.gapsIn"], 0)


if __name__ == "__main__":
    unittest.main()
