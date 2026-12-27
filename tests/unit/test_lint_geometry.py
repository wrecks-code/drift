"""The geometry rule (bin/drift_lib/lint.py): widths, heights, places and the measures it did
not know read every number of their expression, as the size rule does; an opacity in a product or
in a property named for one is a level of its own. An own property read in a measure is one,
whatever its name; there is no allowance list.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import sys
import unittest
from pathlib import Path

BIN = Path(__file__).parents[2] / "bin"
sys.path.insert(0, str(BIN))
from drift_lib import lint  # noqa: E402


class GeometryRule(unittest.TestCase):
    def test_expressions_in_a_popout(self):
        # Width and height in a popout, x and y in a surface or a popout: every number counts.
        for line in ["x: headsetIcon.x + 22 + 12", "width: list.width - 46", "height: visible ? 52 : 0",
                     "width: modes.x - x - 8", "y: card.pad + (title.visible ? title.height + 12 : 0)", "x: parent.width - 20"]:
            self.assertTrue(lint.geometry_literal(line, measures=True, places=True), line)

    def test_where_it_looks(self):
        # Width and height only in a popout, x and y in a surface or a popout.
        self.assertFalse(lint.geometry_literal("width: list.width - 46", measures=False, places=True))
        self.assertFalse(lint.geometry_literal("x: icon.x + 12", measures=True, places=False))
        self.assertTrue(lint.geometry_literal("x: icon.x + 12", places=True))

    def test_measures_it_did_not_know(self):
        # Read everywhere: implicit sizes, border width, Layout's, letter spacing, own measures.
        for line in ["implicitHeight: separator ? 9 : 34", "implicitWidth: 440", "border.width: selected ? 3 : 1",
                     "border.width: 3.5", "Layout.preferredWidth: 200", "Layout.maximumHeight: 120", "font.letterSpacing: 4",
                     "property real rowH: 34", "readonly property real minTileWidth: 112", "property int previewHeight: 62"]:
            self.assertTrue(lint.geometry_literal(line), line)

    def test_steps_pass(self):
        for line in ["height: Sizes.controlS", "width: Sizes.spaceM * 4", "width: 4 * Ui.spaceXS", "x: parent.width / 3",
                     "implicitHeight: 2 * Sizes.spaceXS + 1", "border.width: 2", "border.width: on ? 0 : 1",
                     "width: parent.width * 0.4", "property real rowH: Sizes.rowS", 'text: "width: 40"']:
            self.assertFalse(lint.geometry_literal(line, measures=True, places=True), line)

    def test_opacity_products_and_own_levels(self):
        for line in ["opacity: cap.o * 0.45", "opacity: 0.85 * k", "property real dimOpacity: 0.3",
                     "readonly property real landingOpacity: 0.8"]:
            self.assertTrue(lint.opacity_literal(line), line)
        for line in ["opacity: cap.o * Colours.quietLevel", "opacity: a * b", "property real dimOpacity: 1",
                     "property real dimOpacity: Colours.disabledLevel"]:
            self.assertFalse(lint.opacity_literal(line), line)

    def test_own_properties_by_their_use(self):
        names = {"favoriteSize", "weekCol"}
        self.assertEqual(lint.own_measure("readonly property int favoriteSize: 52", names), "favoriteSize: 52")
        self.assertEqual(lint.own_measure("readonly property real weekCol: 30", names), "weekCol: 30")
        self.assertIsNone(lint.own_measure("property int retries: 52", names))
        self.assertIsNone(lint.own_measure("readonly property real weekCol: Sizes.rowS", names))

    def test_measure_names(self):
        import tempfile
        with tempfile.TemporaryDirectory() as d:
            f = Path(d) / "A.qml"
            f.write_text("Item {\n    size: Config.favoriteSize * l.s\n    x: cal.weekCol; text: other.label\n}\n")
            names = lint.measure_names([f])
        self.assertTrue({"favoriteSize", "weekCol", "s"} <= names)
        self.assertNotIn("label", names)

if __name__ == "__main__":
    unittest.main()
