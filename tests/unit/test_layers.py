"""What opens over Landing stacks above it. Landing is a full-screen layer window of the
launcher; a bar popout or a notification popup opened while it shows must draw above it. Hyprland
stacks layer surfaces by layer, and within one layer by mapping order, so Landing sits on Top (it
maps before anything opened over it) and the search opened by a Super tap stays on Overlay.
Checked in a nested Hyprland (`hyprctl layers`: drift-bar-popout after drift-launcher
on Top, the Weather & Moon popout fully drawn over the search pill).
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).parents[2]
RANK = {"Background": 0, "Bottom": 1, "Top": 2, "Overlay": 3}


def layer_line(path):
    m = re.search(r"^\s*WlrLayershell\.layer: (.*)$", (ROOT / path).read_text(), re.M)
    return m.group(1)


def lowest(path):
    return min(RANK[n] for n in re.findall(r"WlrLayer\.(\w+)", layer_line(path)))


class OverLanding(unittest.TestCase):
    def test_landing_on_top_and_search_on_overlay(self):
        m = re.fullmatch(r'l\.mode === "landing" \? WlrLayer\.(\w+) : WlrLayer\.(\w+)', layer_line("surfaces/launcher/LauncherWindow.qml"))
        self.assertIsNotNone(m, "the launcher's layer follows its mode")
        self.assertEqual(m.group(1), "Top")
        self.assertEqual(m.group(2), "Overlay")

    def test_what_opens_over_it_is_not_lower(self):
        for path in ("surfaces/bar/bar/PopoutLayer.qml", "surfaces/notifications/NotifPopups.qml"):
            with self.subTest(path=path):
                self.assertGreaterEqual(lowest(path), RANK["Top"])


if __name__ == "__main__":
    unittest.main()
