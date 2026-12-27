"""The state rule (bin/drift_lib/lint.py): a colour, border or opacity that reads hover,
press or focus itself fails; Colours.fill(…) takes them, a ring is Sizes.ringWidth.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import sys
import unittest
from pathlib import Path

BIN = Path(__file__).parents[2] / "bin"
sys.path.insert(0, str(BIN))
from drift_lib import lint  # noqa: E402


class StateRule(unittest.TestCase):
    def hits(self, text):
        return sorted(lint.state_hits(text.splitlines()))

    def test_hand_made_states_fail(self):
        self.assertEqual(self.hits("""Rectangle {
    color: hover.hovered || activeFocus ? a : b
    opacity: area.containsMouse ? 1 : 0.6
    border.width: input.activeFocus ? 2 : 1
    border.color: pressed
        ? a : b
}"""), [1, 2, 3, 4])

    def test_the_kit_fill_and_other_states_pass(self):
        self.assertEqual(self.hits("""Rectangle {
    color: Colours.fill(false, tap.pressed, hover.hovered)
    color: selected ? Colours.selected : Ui.fill(false, area.pressed, area.containsMouse, true)
    opacity: enabled ? 1 : Colours.disabledLevel
    // color: hover.hovered ? a : b
    StateLayer { hovered: area.containsMouse }
}"""), [])

    def test_a_ring_is_the_ring_width(self):
        self.assertEqual(self.hits("""Rectangle {
    border.width: selected ? 1 : 0
    border.color: Colours.ring
}
Rectangle {
    border.width: selected ? Sizes.ringWidth : 0
    border.color: Colours.ring
}"""), [1])


if __name__ == "__main__":
    unittest.main()
