"""Parts are self-contained: `drift lint` finds a widget id named outside parts/ and tests/
(`widget_id_names`, `lint_widget_ids` in bin/drift_lib/lint.py), and a part's own helper program
is linked like the shared ones (`install_map`).
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import sys
import unittest
from pathlib import Path

BIN = Path(__file__).parents[2] / "bin"
sys.path.insert(0, str(BIN))
from drift_lib import lint  # noqa: E402
from drift_lib.registry import install_map, registry  # noqa: E402
from drift_lib.update import helpers_by_unit  # noqa: E402


class WidgetIdNames(unittest.TestCase):
    IDS = ["time", "nextMeeting", "date"]

    def test_quotes_and_paths(self):
        text = 'a = "nextMeeting"\nb = \'time\'\nimport "../parts/date/date.js"\n'
        self.assertEqual(lint.widget_id_names(text, self.IDS), [(1, "nextMeeting"), (2, "time"), (3, "date")])

    def test_words_and_longer_names_are_not_widgets(self):
        text = 'the time and date\n"timeout" "nextMeetingX" parts/dates/ `time` driftTime\n'
        self.assertEqual(lint.widget_id_names(text, self.IDS), [])

    def test_the_allowlist_gives_reasons(self):
        for (path, wid), why in lint.WIDGET_IDS_ALLOWED.items():
            self.assertTrue((BIN.parent / path).is_file(), path)
            self.assertGreater(len(why), 20, (path, wid))


class OwnHelpers(unittest.TestCase):
    def test_drift_calendar_is_the_calendar_parts(self):
        parts = {p["id"]: p for p in registry()["parts"]}
        self.assertEqual(install_map(parts["calendar"]).get(".local/bin/drift-calendar"), "parts/calendar/drift-calendar")
        self.assertNotIn("bin/drift-calendar", str(install_map(parts["clipboard"])))

    def test_a_hosted_part_helper_runs_in_its_host(self):
        parts = {"bar": {"qs": "bar", "service": "drift-bar", "helpers": ["nmcli"]},
                 "calendar": {"kind": "page", "host": "bar", "helpers": ["drift-calendar"]},
                 "tools": {"kind": "tool", "helpers": ["x"]}}
        self.assertEqual(helpers_by_unit(parts), {"drift-bar": [("bar", "nmcli"), ("calendar", "drift-calendar")]})


if __name__ == "__main__":
    unittest.main()
