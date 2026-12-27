"""`drift doctor` and `drift migrate` on a settings.json that is JSON but not an object of objects:
one FAIL line, no traceback. Also doctor's lines for an unfinished update and a failing calendar feed, no
Bluetooth line without an adapter, and the backups that stop growing.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import io
import json
import os
import subprocess
import sys
import tempfile
import time
import unittest
from contextlib import redirect_stdout
from pathlib import Path

REPO = Path(__file__).parents[2]
sys.path.insert(0, str(REPO / "bin"))
from drift_lib import common, doctor, migrate, tools  # noqa: E402
from drift_lib.settings import load_store, store_problem  # noqa: E402


def drift(home, *args):
    env = {**os.environ, "DRIFT_HOME": str(home), "XDG_CACHE_HOME": str(home / ".cache")}
    env.pop("DRIFT_LIVE", None)
    return subprocess.run([sys.executable, str(REPO / "bin/drift"), *args], capture_output=True, text=True, env=env, timeout=120)


class Store(unittest.TestCase):
    def test_problems(self):
        self.assertEqual(store_problem({"$version": 1, "driftStyle": {}}), None)
        self.assertEqual(store_problem([]), "is not a JSON object")
        self.assertEqual(store_problem({"$version": 1, "driftStyle": "x", "driftBar": []}),
                         "is not a JSON object of objects (driftBar is a list, driftStyle is a string)")

    def test_load(self):
        with tempfile.TemporaryDirectory() as d:
            f = Path(d) / "settings.json"
            self.assertEqual(load_store(f), ({}, None))
            f.write_text("{")
            self.assertIsNone(load_store(f)[0])
            self.assertIn("unreadable", load_store(f)[1])
            f.write_text('{"driftTime": {"seconds": true}}')
            self.assertEqual(load_store(f), ({"driftTime": {"seconds": True}}, None))

    def test_one_fail_line_and_no_traceback(self):
        for text in ("[]", '{"$version": 1, "driftStyle": "x"}'):
            with tempfile.TemporaryDirectory(prefix="drift-store-") as d, self.subTest(text=text):
                home = Path(d)
                (home / ".config/drift").mkdir(parents=True)
                (home / ".config/drift/settings.json").write_text(text)
                for cmd in ("doctor", "migrate"):
                    r = drift(home, cmd)
                    out = r.stdout + r.stderr
                    self.assertNotIn("Traceback", out, cmd)
                    lines = [l for l in out.splitlines() if l.startswith("FAIL") and "settings.json" in l]
                    self.assertEqual(len(lines), 1, f"{cmd}: {out}")
                    self.assertIn("not a JSON object", lines[0])
                self.assertEqual((home / ".config/drift/settings.json").read_text(), text, "migrate wrote the file")


class Lines(unittest.TestCase):
    def setUp(self):
        common.items.clear()
        old = common.json_out
        common.json_out = True
        self.addCleanup(setattr, common, "json_out", old)

    def lines(self, level=None):
        return [i["text"] for i in common.items if level is None or i["level"] == level]

    def test_unfinished_update(self):
        import drift_lib.update as update
        old = update.pending_data
        self.addCleanup(setattr, update, "pending_data", old)
        update.pending_data = lambda repo: {"from": "0123456789abcdef", "steps": ["restart", "doctor"]}
        doctor.check_pending_update()
        self.assertEqual(len(self.lines("WARN")), 1)
        self.assertIn("restart, doctor", self.lines("WARN")[0])
        self.assertIn("`drift update --back` returns to 0123456789", self.lines("WARN")[0])
        common.items.clear()
        update.pending_data = lambda repo: {}
        doctor.check_pending_update()
        self.assertEqual(self.lines(), [])

    def test_calendar_feed(self):
        with tempfile.TemporaryDirectory() as d:
            old = doctor.DRIFT_CACHE, doctor.active_parts
            self.addCleanup(lambda: (setattr(doctor, "DRIFT_CACHE", old[0]), setattr(doctor, "active_parts", old[1])))
            doctor.DRIFT_CACHE = Path(d) / "drift"  # $XDG_CACHE_HOME/drift (paths.py)
            doctor.active_parts = lambda reg: [{"id": "calendar"}]
            f = Path(d) / "drift/calendar/events.json"
            f.parent.mkdir(parents=True)
            f.write_text(json.dumps({"events": [], "day": "2026-12-11", "fetched": "2026-12-10T08:00:00Z", "error": "HTTP 404 Not Found"}))
            doctor.check_calendar({}, today="2026-12-11")
            self.assertEqual(len(self.lines("WARN")), 1)
            self.assertIn("HTTP 404 Not Found", self.lines("WARN")[0])
            common.items.clear()
            doctor.check_calendar({}, today="2026-12-12")  # not written today: no widget reads it
            self.assertEqual(self.lines(), [])

    def test_no_bluetooth_line_without_an_adapter(self):
        with tempfile.TemporaryDirectory() as d:
            saved = tools.BLUETOOTH_ADAPTERS, tools.installed_parts, tools.run
            self.addCleanup(lambda: (setattr(tools, "BLUETOOTH_ADAPTERS", saved[0]), setattr(tools, "installed_parts", saved[1]),
                                     setattr(tools, "run", saved[2])))
            tools.BLUETOOTH_ADAPTERS, tools.installed_parts = Path(d), lambda reg: [{"id": "clipboard"}]
            tools.run = lambda cmd, *a, **k: (0, "inactive\n", "")
            tools.check_tools({})
            self.assertFalse([l for l in self.lines() if "Bluetooth" in l], self.lines())
            (Path(d) / "hci0").mkdir()
            tools.check_tools({})
            self.assertTrue([l for l in self.lines("WARN") if "Bluetooth" in l], self.lines())


class Backups(unittest.TestCase):
    def test_the_newest_of_each_kind_stay(self):
        with tempfile.TemporaryDirectory() as d:
            folder = Path(d)
            for i in range(12):
                stamp = time.strftime("%Y%m%d-%H%M%S", time.localtime(1_800_000_000 + i * 60))
                (folder / f"settings-before-import-{stamp}.tgz").write_text("x")
                (folder / f"theme-{stamp}").mkdir()
                (folder / stamp).mkdir()   # drift install --replace: the user's own files, never removed
            (folder / "session-before-region-20261209-161830.tgz").write_text("x")
            gone = migrate.prune_backups(keep=10, folder=folder)
            self.assertEqual(gone, 4)
            names = sorted(p.name for p in folder.iterdir())
            self.assertEqual(len([n for n in names if n.startswith("settings-before-import-")]), 10)
            self.assertEqual(len([n for n in names if n.startswith("theme-")]), 10)
            self.assertEqual(len([n for n in names if n[0].isdigit()]), 12)
            self.assertIn("session-before-region-20261209-161830.tgz", names)
            oldest = time.strftime("%Y%m%d-%H%M%S", time.localtime(1_800_000_000))
            self.assertNotIn(f"theme-{oldest}", names)


if __name__ == "__main__":
    unittest.main()
