"""helpers.notify_args: Drift's own notifications from Python, as kit/qs/notify.js."""
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "bin"))
from drift_lib.helpers import notify_args  # noqa: E402


class NotifyArgs(unittest.TestCase):
    def test_one_app_name(self):
        self.assertEqual(notify_args("Display profile not switched", "boom"),
                         ["notify-send", "-a", "Drift", "Display profile not switched", "boom"])

    def test_urgency_icon_actions_and_extra(self):
        self.assertEqual(notify_args("Bar stopped", "restart?", icon="drift", urgency="critical",
                                     actions={"restart": "Restart", "journal": "Journal"}, extra=["--wait"]),
                         ["notify-send", "-a", "Drift", "-u", "critical", "-i", "drift", "-A", "restart=Restart",
                          "-A", "journal=Journal", "--wait", "Bar stopped", "restart?"])


if __name__ == "__main__":
    unittest.main()
