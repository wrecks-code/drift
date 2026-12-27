"""The lint rule against a fixed wait before a check in tests/qml."""
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "bin"))
from drift_lib import lint  # noqa: E402

WAIT = """Item {
    Timer {
        interval: 600
        running: true
        onTriggered: {
            t.check("it ran", done);
        }
    }
}
"""


class FixedWaits(unittest.TestCase):
    def test_a_wait_then_a_check_is_found(self):
        self.assertEqual(lint.fixed_waits(WAIT), [(1, 600)])

    def test_a_short_poll_passes(self):
        self.assertEqual(lint.fixed_waits(WAIT.replace("600", "50")), [])

    def test_the_runs_deadline_passes(self):
        self.assertEqual(lint.fixed_waits(WAIT.replace("600", "30000")), [])

    def test_a_timer_that_checks_nothing_passes(self):
        self.assertEqual(lint.fixed_waits(WAIT.replace('t.check("it ran", done);', "t.next();")), [])

    def test_nested_braces_stay_in_their_timer(self):
        text = "Item {\n    Timer {\n        interval: 50\n        onTriggered: { if (a) { b(); } }\n    }\n    function f() { check(\"x\", true); }\n}\n"
        self.assertEqual(lint.fixed_waits(text), [])


if __name__ == "__main__":
    unittest.main()
