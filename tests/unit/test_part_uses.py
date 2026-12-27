"""A part that needs another part says so in part.json `uses`: every import of another part's
folder and every other part's store a part reads (a surface counts for the part that runs it).
`drift lint` fails on one that is not listed; `drift parts off` names who uses a part, and the
settings app's switch says "Used by …". Shared pieces live in the kit, not in a part: the calendar
feed in kit/services, SystemMonitor in kit/launch.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import io
import re
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).parents[2]
sys.path.insert(0, str(ROOT / "bin"))
from drift_lib import lint, onoff  # noqa: E402
from drift_lib.registry import all_parts, registry  # noqa: E402

REG = registry()


def fixture_reg(*parts):
    """(id, kind, store, qs, uses) per part, plus the core."""
    ps = [dict(id=i, kind=k, store=s, qs=q, name=i.title(), what=i, **({"uses": u} if u else {})) for i, k, s, q, u in parts]
    return {"core": dict(id="style", store="driftStyle", kind="core", name="Appearance", what="s"), "parts": ps}


class TheRepo(unittest.TestCase):
    def test_every_use_is_declared(self):
        self.assertEqual(lint.part_uses_problems(REG), [])

    def test_uses_lists_match_what_the_files_do(self):
        # Declared and found agree, but for what a part reads through a kit service, which no part
        # file shows: Next Meeting and All-Day Events the calendar's store (kit/services/Calendar.qml),
        # Quick Settings and Privacy Indicator the screenshots part's recorder (Recorder.qml).
        found = {k: set(v) for k, v in lint.part_uses_found(REG).items()}
        for p in all_parts(REG):
            declared = set(p.get("uses", []))
            extra = {"calendar"} if p["id"] in ("nextMeeting", "allDayEvents") else set()
            extra |= {"screenshots"} if p["id"] in ("quickSettings", "privacyIndicator") else set()
            with self.subTest(part=p["id"]):
                self.assertEqual(declared, found.get(p["id"], set()) | extra)

    def test_widgets_import_no_other_part_and_no_surface(self):
        for name in ["nextMeeting", "allDayEvents", "networkTraffic", "performanceMonitor"]:
            for f in (ROOT / "parts" / name).glob("*.[qj][ms]*"):
                with self.subTest(file=str(f.relative_to(ROOT))):
                    text = f.read_text()
                    self.assertNotRegex(text, r'import\s+"\.\./calendar|import\s+qs\.bar\b')

    def test_shared_pieces_are_in_the_kit(self):
        for f in ["kit/services/CalendarFeed.qml", "kit/services/CalendarFeedState.qml", "kit/services/calendar.js",
                  "kit/launch/SystemMonitor.qml"]:
            self.assertTrue((ROOT / f).is_file(), f)
        self.assertFalse((ROOT / "surfaces/bar/bar/SystemMonitor.qml").exists())
        self.assertFalse((ROOT / "parts/calendar/CalendarFeed.qml").exists())


class Finding(unittest.TestCase):
    def found(self, files, reg):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            for path, text in files.items():
                (root / path).parent.mkdir(parents=True, exist_ok=True)
                (root / path).write_text(text)
            with mock.patch.object(lint, "PARTS", root / "parts"), mock.patch.object(lint, "SURFACES", root / "surfaces"), \
                    mock.patch.object(lint, "rel", lambda f: str(f.relative_to(root))):
                return {k: sorted(v) for k, v in lint.part_uses_found(reg).items()}

    REG = fixture_reg(("meet", "widget", "driftMeet", "", None), ("cal", "page", "driftCal", "", None),
                      ("dock", "surface", "driftDock", "dock", None), ("launcher", "surface", "driftLauncher", "launcher", None))

    def test_imports_and_store_reads(self):
        got = self.found({
            "parts/meet/Widget.qml": 'import QtQuick\nimport "../cal"\nimport qs.bar\nimport qs.kit\n',
            "parts/meet/m.js": '.import "../cal/events.js" as E\n',
            "parts/cal/Settings.qml": 'import "../../kit"\nreadonly property var c: DriftSettings.store("driftStyle")\n',
            "surfaces/launcher/Config.qml": 'import "parts/dock/geometry.js" as G\nDriftSettings.store("driftDock")\n',
            "surfaces/dock/Config.qml": 'DriftSettings.store("driftDock")\n',
        }, self.REG)
        # A widget's qs.<folder> is the bar's own; the core, the kit and its own part never count.
        self.assertEqual(got, {"launcher": ["dock"], "meet": ["cal"]})

    def test_a_listed_use_passes_an_unlisted_one_fails(self):
        reg = fixture_reg(("meet", "widget", "driftMeet", "", ["cal"]), ("cal", "page", "driftCal", "", ["nope"]))
        with mock.patch.object(lint, "part_uses_found", lambda r: {"meet": {"cal": "parts/meet/Widget.qml:2"}}):
            problems = [p for _o, p in lint.part_uses_problems(reg)]
        self.assertEqual(len(problems), 1)
        self.assertIn("`nope`, which is no part", problems[0])


class SwitchingOff(unittest.TestCase):
    def test_used_by_names_the_parts_that_are_on(self):
        self.assertEqual(sorted(onoff.used_by(REG, "dock")), ["Launcher", "Notifications", "On-Screen Display"])
        self.assertEqual(sorted(onoff.used_by(REG, "dock", off={"launcher", "notifications", "osd"})), [])
        self.assertEqual(sorted(onoff.used_by(REG, "calendar")), ["All-Day Events", "Next Meeting"])

    def test_calendar_cannot_go_and_says_who_needs_it(self):
        out = io.StringIO()
        with redirect_stdout(out), mock.patch.object(onoff, "write_off") as wrote:
            code = onoff.switch(REG, False, ["calendar"])
        self.assertEqual(code, 2)
        wrote.assert_not_called()
        self.assertRegex(out.getvalue(), r"can't switch calendar \(calendar is used by .*Next Meeting")

    def test_an_optional_part_others_use_warns(self):
        out = io.StringIO()
        with redirect_stdout(out), mock.patch.object(onoff, "write_off"), mock.patch.object(onoff, "off_ids", lambda: []), \
                mock.patch.object(onoff, "LIVE", False):
            code = onoff.switch(REG, False, ["dock"])
        self.assertEqual(code, 0)
        self.assertTrue(re.search(r"dock is used by Launcher", out.getvalue()), out.getvalue())


if __name__ == "__main__":
    unittest.main()
