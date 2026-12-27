"""The size rule (bin/drift_lib/lint.py): a radius, text size, gap, margin, padding or icon size
written as a number in surfaces/, parts/ and kit/ fails unless it says why it stays.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import sys
import unittest
from pathlib import Path

BIN = Path(__file__).parents[2] / "bin"
sys.path.insert(0, str(BIN))
from drift_lib import lint  # noqa: E402


class SizeRule(unittest.TestCase):
    def test_literals_are_found(self):
        for line in ["radius: 8", "radius: 28 * DriftSettings.cornerScale", "topLeftRadius: first ? height / 2 : 4",
                     "font.pixelSize: 13", "spacing: 6", "anchors.margins: 12", "anchors.leftMargin: -4",
                     "leftPadding: 10", "size: 22", "implicitSize: 16", "property real textSize: 14",
                     "readonly property real radius: 12 * DriftSettings.cornerScale", "radius: 2.5 * l.s",
                     "size: Math.round(chip.textSize * 1.3)"]:
            self.assertTrue(lint.size_literal(line), line)

    def test_steps_pass(self):
        for line in ["radius: Sizes.radiusM", "radius: height / 2", "radius: Sizes.pill(tall)", "spacing: 0",
                     "border.width: 1", "font.pixelSize: look.textS", "anchors.margins: -Ui.spaceXS",
                     "radius: Sizes.radiusXL * l.s", "spacing: Ui.spaceSM", "width: 140", "x: 12",
                     'text: "size: 12"']:
            self.assertFalse(lint.size_literal(line), line)

    def test_insets(self):
        # A panel's inset is Sizes.panelPad or Sizes.popoutPad, as a `pad` or an `inset` too.
        for line in ["readonly property int pad: 22", "property real inset: 10 * l.s", "readonly property real pillPad: 4"]:
            self.assertTrue(lint.size_literal(line), line)
        for line in ["readonly property int pad: Sizes.panelPad", "property real inset: Sizes.popoutPad * l.s"]:
            self.assertFalse(lint.size_literal(line), line)

    def test_places(self):
        # A bare number of 3 or more as `x:`/`y:`, checked in surfaces and popouts.
        for line in ["x: 20", "y: 14", "x: -6"]:
            self.assertTrue(lint.PLACE_LITERAL.match(line) and abs(float(lint.PLACE_LITERAL.match(line).group(2))) >= 3, line)
        for line in ["x: Sizes.panelPad", "y: card.pad + 4", "x: parent.width - 20", "x: 2"]:
            m = lint.PLACE_LITERAL.match(line)
            self.assertFalse(m and float(m.group(2)) >= 3, line)

    def test_popout_measures(self):
        """In a widget's popout a bare width, height, x or y of 3 or more fails; steps and sums pass."""
        hit = lambda line: (m := lint.MEASURE_LITERAL.match(line)) and float(m.group(2)) >= 3
        for line in ["height: 36", "width: 52", "height: 6", "x: 46", "y: -8"]:
            self.assertTrue(hit(line), line)
        for line in ["height: Sizes.controlS", "width: parent.width", "height: width", "width: 1", "height: 2",
                     "width: Sizes.iconL + 4", "height: implicitHeight + 8"]:
            self.assertFalse(hit(line), line)

    def test_round_shapes(self):
        """A round shape by hand fails; Sizes.pill / Sizes.circle and a halved radius step pass."""
        for line in ["radius: height / 2", "radius: width / 2", "radius: b.width / 2", "radius: d / 2", "radius: t.thick / 2",
                     "radius: Math.min(width, height) / 2", "radius: height / 2 * DriftSettings.cornerScale", "topLeftRadius: cell.first ? height / 2 : Ui.radiusXS",
                     "Rectangle { width: 40; height: 5; radius: height / 2; color: Ui.surfaceText }"]:
            self.assertTrue(lint.HALF_RADIUS.search(line), line)
        for line in ["radius: Sizes.pill(height)", "radius: Ui.circle(width)", "radius: Sizes.pill(height, look.corner)",
                     "radius: Ui.radiusM / 2", "radiusX: (ring.width - ring.stroke) / 2", "width: height / 2", "radius: height / 20"]:
            self.assertFalse(lint.HALF_RADIUS.search(line), line)

    def test_pill_sizes(self):
        """Tall or wide on a PillButton fails; on a DriftInput, or `size`/`width` on a PillButton, passes."""
        qml = "PillButton {\n    tall: 40\n    onTapped: { go() }\n    wide: 96\n}\nDriftInput {\n    tall: 38\n}\nRow { PillButton { size: \"l\"; width: 3 } }\n"
        self.assertEqual(lint.pill_size_props(qml), [(1, "tall"), (3, "wide")])

    def test_font_names(self):
        self.assertTrue(lint.FONT_LITERAL.search('font.family: "JetBrains Mono"'))
        self.assertTrue(lint.FONT_LITERAL.search('font.family: f.mono ? "JetBrains Mono" : Sizes.font'))
        self.assertFalse(lint.FONT_LITERAL.search('font.family: "Material Symbols Rounded"'))
        self.assertFalse(lint.FONT_LITERAL.search("font.family: Sizes.mono"))


if __name__ == "__main__":
    unittest.main()
