"""`drift settings set|reset|list|diff|export|import`: typed by the default, checked
against the part's range, nothing written on a bad key or value, the file before kept, a partial
file merged in, and export | import changes nothing. `list --shared/--machine`: the split of
part.json `machineKeys`.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import json
import subprocess
import tempfile
import unittest
from pathlib import Path

BIN = Path(__file__).parents[2] / "bin"


class SettingsCli(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.file = Path(self.tmp.name) / "settings.json"

    def drift(self, *args, stdin=None):
        r = subprocess.run([str(BIN / "drift"), "settings", args[0], "--file", str(self.file), *args[1:]],
                           input=stdin, capture_output=True, text=True, timeout=60)
        return r.returncode, r.stdout

    def stored(self):
        return json.loads(self.file.read_text())

    def test_set_typed_and_checked(self):
        self.assertEqual(self.drift("set", "driftHypr", "gapsOut", "13")[0], 0)
        self.assertEqual(self.drift("set", "driftTime", "showSeconds", "true")[0], 0)
        self.assertEqual(self.stored(), {"$version": 1, "driftHypr": {"gapsOut": 13}, "driftTime": {"showSeconds": True}})
        before = self.file.read_text()
        for args in (("driftHypr", "nope", "1"), ("driftNope", "x", "1"), ("driftHypr", "gapsOut", "lots"),
                     ("driftHypr", "gapsOut", "999"), ("driftHypr", "animations", "maybe")):
            code, out = self.drift("set", *args)
            self.assertNotEqual(code, 0, args)
            self.assertIn("nothing written", out)
            self.assertEqual(self.file.read_text(), before, args)
        # A list as JSON.
        self.assertEqual(self.drift("set", "driftServices", "appIdSubstitutions", '[{"pattern": "a", "replacement": "b", "type": "exact"}]')[0], 0)
        self.assertEqual(self.stored()["driftServices"]["appIdSubstitutions"][0]["pattern"], "a")

    def test_reset_list_diff(self):
        self.drift("set", "driftHypr", "gapsOut", "13")
        self.drift("set", "driftHypr", "gapsIn", "4")
        code, out = self.drift("list", "--changed", "--json")
        self.assertEqual(json.loads(out), {"driftHypr": {"gapsIn": 4, "gapsOut": 13}})
        self.assertIn("driftHypr.gapsOut = 13  (default 12)", self.drift("list", "--changed")[1])
        self.assertIn("driftTime.showSeconds = false", self.drift("list")[1])
        self.drift("reset", "driftHypr", "gapsOut")
        self.assertEqual(self.stored()["driftHypr"], {"gapsIn": 4})
        # The version kept before the reset still had it.
        self.assertIn("driftHypr.gapsOut: 13 -> (unset)", self.drift("diff")[1])
        self.drift("reset", "driftHypr")
        self.assertNotIn("driftHypr", self.stored())

    def test_shared_and_machine(self):
        self.drift("set", "driftHypr", "gapsOut", "13")
        self.drift("set", "driftDock", "monitors", "focused")
        self.drift("set", "driftIdle", "dimSeconds", "15")
        shared = json.loads(self.drift("list", "--changed", "--json", "--shared")[1])
        machine = json.loads(self.drift("list", "--changed", "--json", "--machine")[1])
        # The dock's monitors and all of Screen & Sleep (`["*"]`) stay here; the gaps are shared.
        self.assertEqual(shared, {"driftHypr": {"gapsOut": 13}})
        self.assertEqual(machine, {"driftDock": {"monitors": "focused"}, "driftIdle": {"dimSeconds": 15}})
        self.assertNotEqual(self.drift("list", "--shared", "--machine")[0], 0)

    def test_split_store(self):
        import sys
        sys.path.insert(0, str(BIN))
        from drift_lib.settings import machine_keys, split_store
        m = machine_keys()
        self.assertEqual(m["driftIdle"], {"*"})
        self.assertIn("leftItems", m["driftBar"])
        shared, mine = split_store({"$version": 1, "driftBar": {"size": "large", "leftItems": ["time"]},
                                    "driftIdle": {"lidClosed": "lock"}, "widget:mine": {"display": "full"}}, m)
        self.assertEqual(shared, {"driftBar": {"size": "large"}, "widget:mine": {"display": "full"}})
        self.assertEqual(mine, {"$version": 1, "driftBar": {"leftItems": ["time"]}, "driftIdle": {"lidClosed": "lock"}})

    def test_export_import(self):
        self.drift("set", "driftHypr", "gapsOut", "13")
        self.assertEqual(self.drift("set", "driftCalendar", "stripPattern", "Zürich")[0], 0)
        before = self.file.read_bytes()
        _, exported = self.drift("export")
        self.assertEqual(self.drift("import", "-", stdin=exported)[0], 0)
        self.assertEqual(self.file.read_bytes(), before)
        # A partial file is merged; unknown stores, keys and wrong types are named and left out.
        code, out = self.drift("import", "-", stdin='{"driftHypr": {"gapsIn": 3, "border": "thick"}, "driftNope": {"a": 1}, "driftTime": {"nope": 1}}')
        self.assertEqual(code, 0)
        self.assertEqual(self.stored()["driftHypr"], {"gapsOut": 13, "gapsIn": 3})
        for name in ("driftHypr.border", "driftNope", "nope"):
            self.assertIn(name, out)
        self.assertEqual(self.drift("import", "-", stdin="[1]")[0], 2)

    def test_get_services(self):
        self.assertEqual(subprocess.run([str(BIN / "drift"), "settings", "get", "--file", str(self.file), "driftServices", "appIdSubstitutions"],
                                        capture_output=True, text=True).stdout.strip(), "[]")


if __name__ == "__main__":
    unittest.main()
