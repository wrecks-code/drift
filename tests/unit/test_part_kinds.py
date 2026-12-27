"""Part kinds by a rule a reader can see: a `page` is a settings page and nothing of its own
running, a `tool` runs something of its own; the parts table's "Runs as" says where every part runs."""
import io
import json
import sys
import unittest
from contextlib import redirect_stdout
from unittest import mock
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parents[2] / "bin"))
from drift_lib import onoff, tools  # noqa: E402
from drift_lib.docs import docs_table, runs_as  # noqa: E402
from drift_lib.registry import all_parts, kind_by_rule, registry  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]


class Rule(unittest.TestCase):
    def test_a_store_and_nothing_running_is_a_page(self):
        self.assertEqual(kind_by_rule({"store": "driftX"}), "page")
        self.assertEqual(kind_by_rule({"store": "driftX", "host": "bar"}), "page")

    def test_a_unit_service_or_qs_of_its_own_is_a_tool(self):
        for own in ({"service": "drift-x"}, {"units": ["x"]}, {"qs": "x"}):
            self.assertEqual(kind_by_rule({"store": "driftX", **own}), "tool", own)

    def test_no_store_is_a_tool(self):
        self.assertEqual(kind_by_rule({"units": ["cliphist"]}), "tool")
        self.assertEqual(kind_by_rule({}), "tool")

    def test_every_part_keeps_the_rule(self):
        for p in all_parts(registry()):
            if p["kind"] in ("page", "tool"):
                self.assertEqual(p["kind"], kind_by_rule(p), p["id"])

    def test_the_schema_states_the_rule(self):
        schema = json.loads((ROOT / "schemas/part.schema.json").read_text())
        self.assertIn("kind_by_rule", schema["properties"]["kind"]["description"])


class RunsAs(unittest.TestCase):
    def test_every_part_says_where_it_runs(self):
        reg = registry()
        for p in all_parts(reg):
            if p["kind"] != "core":
                self.assertTrue(runs_as(reg, p), p["id"])

    def test_a_page_without_a_host_runs_in_the_settings_app(self):
        reg = registry()
        hypr = next(p for p in all_parts(reg) if p["id"] == "hypr")
        self.assertEqual(runs_as(reg, hypr), "inside `drift-settings.service`")

    def test_a_tools_units_are_its_runs(self):
        reg = registry()
        updates = next(p for p in all_parts(reg) if p["id"] == "updates")
        self.assertEqual(runs_as(reg, updates), "`drift-sysupdates.timer`")

    def test_the_docs_table_has_no_empty_runs_as(self):
        for row in docs_table(registry()).splitlines()[2:]:
            self.assertNotEqual(row.rstrip("| ").rsplit("|", 1)[-1].strip(), "", row)



class ClipboardOwnsCliphist(unittest.TestCase):
    """Tools went into Clipboard: cliphist is the clipboard part's unit, so switching
    Clipboard off stops the history being recorded, and doctor and `drift parts` agree."""

    def setUp(self):
        self.parts = {p["id"]: p for p in all_parts(registry())}

    def test_the_unit_and_helper_are_the_clipboards(self):
        self.assertNotIn("tools", self.parts)
        self.assertFalse((ROOT / "parts/tools").exists())
        clip = self.parts["clipboard"]
        self.assertEqual((clip["units"], clip["fallbackUnits"], clip["helpers"]), (["cliphist", "drift-clip-share"], ["cliphist"], ["drift-clip-store", "drift-clip-share"]))
        self.assertTrue((ROOT / "parts/clipboard/drift-clip-store").is_file())
        self.assertIn("nothing you copy is recorded", clip["offNote"])

    def test_off_stops_the_picker_and_cliphist(self):
        calls = []
        with redirect_stdout(io.StringIO()), mock.patch.object(onoff, "write_off"), mock.patch.object(onoff, "off_ids", lambda: []), \
                mock.patch.object(onoff, "LIVE", True), mock.patch.object(onoff, "installed", lambda p: True), \
                mock.patch.object(onoff, "set_unit", lambda u, on, start: calls.append((u, on)) or True):
            self.assertEqual(onoff.switch(registry(), False, ["clipboard"]), 0)
            self.assertEqual(onoff.switch(registry(), True, ["clipboard"]), 0)
        self.assertEqual(calls, [("drift-clipboard.service", False), ("cliphist.service", False), ("drift-clip-share.service", False),
                                 ("drift-clipboard.service", True), ("cliphist.service", True), ("drift-clip-share.service", True)])

    def test_doctor_checks_cliphist_with_the_parts_needs(self):
        self.assertFalse(hasattr(tools, "tool_programs"))
        self.assertIn("cliphist", self.parts["clipboard"]["needs"])


if __name__ == "__main__":
    unittest.main()
