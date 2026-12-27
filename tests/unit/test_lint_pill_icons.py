"""Lint rule for icons in a bar pill: a built-in widget's icon is a FamilyIcon, so it shows in both icon families.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import sys
import tempfile
import unittest
from pathlib import Path

BIN = Path(__file__).parents[2] / "bin"
sys.path.insert(0, str(BIN))
from drift_lib import lint  # noqa: E402


def problems(src, family=True):
    with tempfile.TemporaryDirectory() as d:
        f = Path(d) / "Widget.qml"
        f.write_text(src)
        return lint.pill_text_problems(f, family=family)


BOTH = """import QtQuick
Row {
    FamilyIcon {
        id: icon
        materialName: "notifications"
        BellIcon { anchors.fill: parent; litColor: icon.litColor }
    }
}
"""

MATERIAL_ONLY = """import QtQuick
Row {
    BarIcon { name: "event" }
}
"""

DRAWN_ONLY = """import QtQuick
Row {
    BellIcon { litColor: "white" }
}
"""

ALIASED = """import QtQuick
Row {
    component Icon: FamilyIcon {
        materialName: "memory"
        HwIcon { anchors.fill: parent }
    }
    Icon { }
}
"""


class PillIcons(unittest.TestCase):
    def test_both_families_pass(self):
        self.assertEqual(problems(BOTH), [])
        self.assertEqual(problems(ALIASED), [])

    def test_one_family_fails(self):
        self.assertEqual(len(problems(MATERIAL_ONLY)), 1)
        self.assertEqual(len(problems(DRAWN_ONLY)), 1)

    def test_drop_ins_are_not_held_to_it(self):
        self.assertEqual(problems(MATERIAL_ONLY, family=False), [])


class PillDots(unittest.TestCase):
    """The dot between groups in a pill is a BarDot, never a BarText with a dot."""
    def test_dot_as_text_fails(self):
        for dot in ("·", "•", " • "):
            self.assertTrue(lint.PILL_DOT_TEXT.search('Row {\n    BarText {\n        look: root.look\n        text: "%s"\n    }\n}' % dot), dot)

    def test_bardot_and_text_with_a_dot_pass(self):
        self.assertIsNone(lint.PILL_DOT_TEXT.search('Row {\n    BarDot { look: root.look }\n    BarText { text: "CPU · GPU" }\n}'))


if __name__ == "__main__":
    unittest.main()
