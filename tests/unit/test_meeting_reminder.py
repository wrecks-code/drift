"""Next Meeting's reminder: the shell line Meetings.qml runs per due meeting, run here as the
widget runs it, from two bars at once and again later, against stand-ins for notify-send and
xdg-open. A meeting sends exactly one notification; Join opens its link."""
import os
import re
import subprocess
import tempfile
import unittest
from pathlib import Path

WIDGET = Path(__file__).parents[2] / "parts/nextMeeting/Meetings.qml"


def script():
    m = re.search(r"\"sh\", \"-c\", '([^']*drift-meeting-reminders[^']*)'", WIDGET.read_text())
    assert m, "the reminder's shell line is not in Meetings.qml"
    return m.group(1)


class Reminder(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="drift-remind-")
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        stubs = self.root / "stubs"
        stubs.mkdir()
        (stubs / "notify-send").write_text('#!/bin/sh\necho "$*" >>"$LOG/notes"\nsleep 0.2\necho "${PICK:-}"\n')
        (stubs / "xdg-open").write_text('#!/bin/sh\necho "$*" >>"$LOG/opened"\n')
        for s in stubs.iterdir():
            s.chmod(0o755)
        self.run_dir = self.root / "run"
        self.run_dir.mkdir()
        self.env = {**os.environ, "PATH": f"{stubs}:{os.environ['PATH']}", "LOG": str(self.root)}

    def remind(self, key, url, pick=""):
        note = ["notify-send", "-a", "Drift", "-i", "x-office-calendar"] + (["-A", "join=Join"] if url else []) + ["Sync", "Starts in 5 minutes"]
        return subprocess.Popen(["sh", "-c", script(), "sh", str(self.run_dir), key, url, *note], env={**self.env, "PICK": pick})

    def lines(self, name):
        f = self.root / name
        return f.read_text().splitlines() if f.exists() else []

    def test_one_notification_per_meeting_however_many_bars(self):
        procs = [self.remind("m1@2030-01-07T09:00:00Z", "") for _ in range(3)]
        for p in procs:
            p.wait(timeout=10)
        self.remind("m1@2030-01-07T09:00:00Z", "").wait(timeout=10)
        self.assertEqual(len(self.lines("notes")), 1, self.lines("notes"))
        self.remind("m2@2030-01-07T10:00:00Z", "").wait(timeout=10)
        self.assertEqual(len(self.lines("notes")), 2)

    def test_join_opens_the_link(self):
        self.remind("m3@x", "https://meet.example/abc", pick="join").wait(timeout=10)
        self.assertIn("join=Join", self.lines("notes")[0])
        self.assertEqual(self.lines("opened"), ["https://meet.example/abc"])
        self.remind("m4@x", "https://meet.example/def").wait(timeout=10)
        self.assertEqual(self.lines("opened"), ["https://meet.example/abc"], "dismissed: nothing opens")


if __name__ == "__main__":
    unittest.main()
