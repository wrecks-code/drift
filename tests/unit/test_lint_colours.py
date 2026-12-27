"""The colour rule (bin/drift_lib/lint.py): a colour literal in surfaces/, parts/ and kit/ fails
unless it says why it stays. Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import sys
import unittest
from pathlib import Path

BIN = Path(__file__).parents[2] / "bin"
sys.path.insert(0, str(BIN))
from drift_lib import lint  # noqa: E402


class ColourRule(unittest.TestCase):
    def test_literals_are_found(self):
        for line in ['color: "white"', 'border.color: "black"', 'color: "#e6e1e5"', 'color: "#80938f99"',
                     "color: Qt.rgba(1, 1, 1, 0.1)", "c.fillStyle = Qt.rgb(0, 0, 0)", "x: Qt.hsla(0, 0, 1, 1)"]:
            self.assertTrue(lint.COLOUR_LITERAL.search(line), line)

    def test_roles_pass(self):
        for line in ["color: Colours.text", "color: Colours.fill(sel, false, hovered)", 'color: "transparent"',
                     "color: Qt.alpha(look.surfaceText, look.states.hover)", "litColor: P.roles.on_surface",
                     'name: "white_balance"']:
            self.assertFalse(lint.COLOUR_LITERAL.search(line), line)

    def test_exempt_on_the_line_the_line_before_or_the_file(self):
        lines = ['color: "white" // colour-exempt: an invisible dot', "// colour-exempt: a canvas cut", 'c.fillStyle = "#000"', 'color: "white"']
        self.assertTrue(lint.colour_exempt(lines, 0, False))
        self.assertTrue(lint.colour_exempt(lines, 2, False))
        self.assertFalse(lint.colour_exempt(lines, 3, False))
        self.assertTrue(lint.colour_exempt(lines, 3, True))


if __name__ == "__main__":
    unittest.main()
