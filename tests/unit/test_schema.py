"""schemas/ and bin/drift_lib/schema.py: the repo's part.json files, deps.json and the
drop-in template and the example widgets have their schema's shape, and the checker says what is wrong where.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import json
import sys
import unittest
from pathlib import Path

REPO = Path(__file__).parents[2]
sys.path.insert(0, str(REPO / "bin"))
from drift_lib import schema  # noqa: E402


class Schemas(unittest.TestCase):
    def test_the_repo_has_their_shape(self):
        files = [("part", f) for f in sorted((REPO / "parts").glob("*/part.json"))]
        files += [("deps", REPO / "deps.json"), ("widget", REPO / "templates/drop-in/widget.json")]
        files += [("widget", f) for f in sorted((REPO / "examples/widgets").glob("*/widget.json"))]
        for name, f in files:
            with self.subTest(f=str(f.relative_to(REPO))):
                self.assertEqual(schema.problems(json.loads(f.read_text()), schema.load(name)), [])

    def test_each_schema_is_one_the_checker_reads(self):
        for f in sorted((REPO / "schemas").glob("*.schema.json")):
            s = json.loads(f.read_text())
            self.assertEqual(s["$schema"], "https://json-schema.org/draft/2020-12/schema", f.name)
            self.assertEqual(s["type"], "object", f.name)

    def test_part_json_values_have_their_type(self):
        part = {"kind": "widget", "name": "Dock", "what": "The dock", "optional": "yes", "shortcuts": ["a", "a"],
                "colour": "red", "migrations": [{"to": "x"}]}
        self.assertEqual(schema.problems(part, schema.load("part")), [
            'optional: should be boolean, is "yes"', "shortcuts: an entry twice", "colour: unknown key", "migrations[0]: no from"])
        self.assertEqual(schema.problems({"kind": "thing", "name": "", "what": "x"}, schema.load("part")),
                         ['kind: one of "widget", "surface", "page", "tool", "core", not "thing"', "name: empty"])

    def test_a_migration_step_has_the_keys_drift_migrate_reads(self):
        from drift_lib.settings import MIGRATION_FIELDS
        self.assertEqual(set(schema.load("part")["$defs"]["migration"]["properties"]), MIGRATION_FIELDS)

    def test_deps_entries(self):
        deps = {"deps": [{"id": "x", "check": {"command": "a", "font": "b"}, "what": "w", "without": "", "arch": None,
                          "ubuntu": 3, "minVersion": {"argv": ["x"], "min": "1"}, "parts": ["dock"]}], "sources": {"s": {"title": "S"}}}
        self.assertEqual(schema.problems(deps, schema.load("deps")), [
            "deps[0].check: at most 1 keys", "deps[0].without: empty", "deps[0].ubuntu: should be string or null, is 3",
            'deps[0].minVersion.min: "1" does not match ^[0-9]+(\\.[0-9]+)+$', "deps[0].parts: unknown key", "sources.s: no steps"])

    def test_a_drop_in_manifest(self):
        self.assertEqual(schema.problems({"zone": "top", "popoutWidth": 0, "extra": 1}, schema.load("widget")),
                         ['zone: one of "left", "center", "right", not "top"', "popoutWidth: at least 1", "extra: unknown key"])
        self.assertEqual(schema.problems({}, schema.load("widget")), [])

    def test_a_drop_ins_programs_are_a_list_of_names(self):
        shape = schema.load("widget")
        self.assertEqual(schema.problems({"needs": ["curl", "notify-send", "lua5.4", "g++"]}, shape), [])
        for wrong in ("curl", {"curl": "7"}, [1], [""], ["curl -s"], ["/usr/bin/curl"], ["../curl"], ["curl; reboot"], ["curl", "curl"]):
            self.assertTrue(schema.problems({"needs": wrong}, shape), wrong)


if __name__ == "__main__":
    unittest.main()
