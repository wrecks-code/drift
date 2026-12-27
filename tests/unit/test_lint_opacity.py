"""The opacity rule (bin/drift_lib/lint.py): an `opacity:` set to a level of its own fails;
levels are the state layers and quiet/track from kit/qs/palette.js.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import sys
import unittest
from pathlib import Path

BIN = Path(__file__).parents[2] / "bin"
sys.path.insert(0, str(BIN))
from drift_lib import lint  # noqa: E402


class OpacityRule(unittest.TestCase):
    def test_levels_of_their_own_are_found(self):
        for line in ["opacity: 0.5", "opacity: enabled ? 1 : 0.45", "opacity: a ? 0.12 : b ? 0.06 : 0", "opacity: x ?? 0.3",
                     "    opacity: .7"]:
            self.assertTrue(lint.opacity_literal(line), line)

    def test_levels_pass(self):
        for line in ["opacity: 1", "opacity: 0", "opacity: enabled ? 1 : Colours.disabledLevel", "opacity: Ui.quietLevel",
                     "opacity: look.states.quiet", "opacity: panelOpacity / 100", "opacity: ap.o", 'text: "opacity: 0.5"']:
            self.assertFalse(lint.opacity_literal(line), line)


if __name__ == "__main__":
    unittest.main()
