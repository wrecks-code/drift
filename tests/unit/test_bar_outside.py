"""A click on another monitor closes an open bar popout, and nothing of the bar is mapped on
the other monitors for it (kit's OutsideClicks put an empty overlay window there, which stood
over a fullscreen app on that monitor). binds.lua's click bind tells the bar about that click; up to
0.56 a nested Hyprland also handed it to the popout's window, which holds the keyboard (Exclusive)
and whose click-outside area reaches far past it. Checked in a nested Hyprland with real clicks:
`tests/showcase/make.sh --check bar_fullscreen`. This holds the files to it.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).parents[2]


class OutsideOtherMonitors(unittest.TestCase):
    def test_bar_maps_nothing_on_other_monitors(self):
        text = (ROOT / "surfaces/bar/bar/Bar.qml").read_text()
        self.assertNotIn("OutsideClicks", text, "no window on the other monitors while a popout is open")

    def test_popout_takes_the_keyboard(self):
        text = (ROOT / "surfaces/bar/bar/PopoutLayer.qml").read_text()
        self.assertRegex(text, r"keyboardFocus: win\.shown \? WlrKeyboardFocus\.Exclusive", "Escape and Tab need the keyboard")

    def test_click_outside_reaches_past_the_window(self):
        text = (ROOT / "surfaces/bar/bar/PopoutLayer.qml").read_text()
        m = re.search(r"\n    ClickOutside \{(.*?)\n    \}\n", text, re.S)
        self.assertIsNotNone(m, "the popout window's click-outside area (kit/qs/ClickOutside.qml)")
        self.assertNotIn("reach:", m.group(1))
        self.assertIn("win.strip.closePopout()", m.group(1))

if __name__ == "__main__":
    unittest.main()
