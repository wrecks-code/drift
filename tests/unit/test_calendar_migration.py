"""drift · Calendar: the keys Next Meeting and All-Day Events shared move into driftCalendar
with the real parts' declared migrations. Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import copy
import json
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parents[2] / "bin"))
from drift_lib.registry import registry  # noqa: E402
from drift_lib.settings import declared_migrations, run_migrations  # noqa: E402

STORES = json.loads((Path(__file__).parent / "fixtures" / "calendar-migration.json").read_text())


def migrated(store):
    s = copy.deepcopy(store)
    done = run_migrations(s, declared_migrations(registry()))
    return s, done


class CalendarMigration(unittest.TestCase):
    def test_an_older_store_becomes_one_calendar_store(self):
        s, _ = migrated(STORES["before"])
        self.assertEqual(s, STORES["after"])

    def test_a_second_run_changes_nothing(self):
        s, _ = migrated(STORES["after"])
        self.assertEqual(s, STORES["after"])

    def test_every_shared_key_moves(self):
        s, _ = migrated({"driftNextMeeting": {"calendarCommand": "gnome-calendar", "dayLink": "https://c.example/{date}", "refreshSeconds": 60, "agendaDays": 3},
                         "driftAllDayEvents": {"refreshMinutes": 10, "titleWidth": 200}})
        self.assertEqual(s, {"driftNextMeeting": {"agendaDays": 3}, "driftAllDayEvents": {"titleWidth": 200},
                             "driftCalendar": {"calendarCommand": "gnome-calendar", "dayLink": "https://c.example/{date}", "refreshMinutes": 10}})

    def test_two_different_values_next_meeting_wins(self):
        # The rule when the widgets disagreed: Next Meeting's value is kept, All-Day Events' is
        # dropped (migrate names it). A value only one widget has always moves.
        s, done = migrated({"driftNextMeeting": {"cancelledPrefixes": "Canceled", "calendarCommand": "a"},
                            "driftAllDayEvents": {"cancelledPrefixes": "Abgesagt", "calendarCommand": "b"}})
        self.assertEqual(s, {"driftCalendar": {"cancelledPrefixes": ["Canceled"], "calendarCommand": "a"}})
        self.assertIn("driftAllDayEvents.cancelledPrefixes dropped, driftCalendar.cancelledPrefixes is already set", done)
        s, _ = migrated({"driftAllDayEvents": {"cancelledPrefixes": "Abgesagt"}})
        self.assertEqual(s, {"driftCalendar": {"cancelledPrefixes": ["Abgesagt"]}})

    def test_a_value_set_on_the_calendar_page_is_kept(self):
        s, _ = migrated({"driftCalendar": {"hideTitles": "Lunch"}, "driftNextMeeting": {"hideTitles": "Abwesend"}})
        self.assertEqual(s, {"driftCalendar": {"hideTitles": ["Lunch"]}})


if __name__ == "__main__":
    unittest.main()
