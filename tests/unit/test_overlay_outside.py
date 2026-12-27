"""A surface that holds the keyboard on one monitor maps nothing on the others: kit's Overlay
(power menu, clipboard, the password and pairing prompts), the overview on the pointer's monitor,
the switcher and the launcher's search put an empty window there, which stood over a
fullscreen app on that monitor and never got a click. A click on another monitor closes it through
binds.lua's click bind (SurfaceState); up to 0.56 a nested Hyprland also handed that press to the window
that holds the keyboard, whose click-outside area reaches far past it (as the bar popout). Checked in a nested Hyprland with real clicks:
`tests/showcase/make.sh --check power_fullscreen clipboard_fullscreen overview_fullscreen
switcher_fullscreen launcher_fullscreen`. This holds the files to it.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).parents[2]


def click_outside(text):
    """The body of the ClickOutside that closes on "a click outside"."""
    m = re.search(r"ClickOutside \{([^{}]*?close\(\"a click outside\"\)[^{}]*?)\}", text, re.S)
    return m.group(1) if m else None


class OverlayOutside(unittest.TestCase):
    def test_no_catcher_windows(self):
        self.assertFalse((ROOT / "kit/qs/OutsideClicks.qml").exists())
        for f in [*ROOT.glob("surfaces/**/*.qml"), *ROOT.glob("parts/**/*.qml"), *ROOT.glob("kit/**/*.qml")]:
            with self.subTest(file=str(f.relative_to(ROOT))):
                self.assertNotRegex(f.read_text(), r"\bOutsideClicks\s*\{")

    def test_owner_has_a_window_only_on_its_monitor(self):
        text = (ROOT / "kit/qs/OverlayOwner.qml").read_text()
        self.assertRegex(text, r"function windowOn\(name\) \{\s*return name === screenName && mapped;")

    def test_launcher_maps_only_its_monitor(self):
        # Neither the search nor Landing has a window on the other monitors.
        text = (ROOT / "surfaces/launcher/LauncherWindow.qml").read_text()
        self.assertRegex(text, r"\n    visible: l\.mapped && main\n")

    def test_click_outside_reaches_past_the_window(self):
        # One area for all: ClickOutside reaches Sizes.beyond past its window.
        area = (ROOT / "kit/qs/ClickOutside.qml").read_text()
        self.assertRegex(area, r"\nMouseArea \{")
        self.assertIn("anchors.margins: reach ? -Sizes.beyond : 0", area)
        beyond = int(re.search(r"readonly property int beyond: (\d+)", (ROOT / "kit/qs/Sizes.qml").read_text()).group(1))
        self.assertGreaterEqual(beyond, 3 * 7680, "wider than a row of monitors")
        cases = {
            "kit/qs/Overlay.qml": None,
            "surfaces/switcher/Switcher.qml": None,
            "surfaces/overview/Overview.qml": "reach: !Config.onAll",
            "surfaces/launcher/LauncherWindow.qml": 'reach: l.mode === "search"',
        }
        for path, reach in cases.items():
            with self.subTest(file=path):
                body = click_outside((ROOT / path).read_text())
                self.assertIsNotNone(body, "the window's click-outside area")
                if reach:
                    self.assertIn(reach, body)
                else:
                    self.assertNotIn("reach:", body)
                self.assertNotIn("anchors.margins", body)

    def test_one_beyond(self):
        # The reach is written once, in Sizes.
        hits = [str(f.relative_to(ROOT)) for d in ("surfaces", "kit", "parts") for f in (ROOT / d).rglob("*.qml")
                if "beyond: 100000" in f.read_text()]
        self.assertEqual(hits, ["kit/qs/Sizes.qml"])

if __name__ == "__main__":
    unittest.main()
