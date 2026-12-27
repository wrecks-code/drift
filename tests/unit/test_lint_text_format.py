"""The text format rule (bin/drift_lib/lint.py): a Text in surfaces/, parts/ and templates/ says
its textFormat, so a window title or file name that looks like markup is drawn as it is.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import re
import sys
import unittest
from pathlib import Path

REPO = Path(__file__).parents[2]
sys.path.insert(0, str(REPO / "bin"))
from drift_lib import lint  # noqa: E402


class TextFormatRule(unittest.TestCase):
    def test_text_items_are_found(self):
        self.assertTrue(lint.TEXT_ITEM.search("        Text {"))
        self.assertTrue(lint.TEXT_ITEM.search("Text { text: x }"))
        # a Text after a property on the same line is one too.
        for line in ["    delegate: Text {", "sourceComponent: Text {", "        contentItem: Text {"]:
            self.assertTrue(lint.TEXT_ITEM.search(line), line)
        for line in ["TextInput {", "MaterialIcon {", "elide: Text.ElideRight", "BarText {", "delegate: BarText {",
                     "    // a Text { in a comment"]:
            self.assertFalse(lint.TEXT_ITEM.search(line), line)

    def test_delegate_text_without_format_fails(self):
        # The power menu's list of windows still open had exactly this shape.
        lines = ["ListView {", "    delegate: Text {", "        required property var modelData", "        text: modelData.name", "    }", "}"]
        i = next(n for n, l in enumerate(lines) if lint.TEXT_ITEM.search(l))
        self.assertEqual(i, 1)
        self.assertNotIn("textFormat", lint.text_block(lines, i))

    def test_block_ends_with_its_brace(self):
        lines = ["Text {", "    text: a", "    Behavior on x { N {} }", "}", "Text {", "    textFormat: Text.PlainText", "}"]
        self.assertNotIn("textFormat", lint.text_block(lines, 0))
        self.assertIn("textFormat", lint.text_block(lines, 4))
        self.assertIn("textFormat", lint.text_block(["Text { textFormat: Text.PlainText; text: t }"], 0))

    def test_no_file_is_left_out(self):
        # The last ones are cleared.
        self.assertFalse(hasattr(lint, "TEXT_FORMAT_PENDING"))

    def test_kit_labels_take_outside_text_as_plain(self):
        # Notification action labels reach PillButton, tray menu labels MenuRow: both draw them plain.
        for name in ["kit/qs/PillButton.qml", "kit/qs/MenuRow.qml"]:
            text = (REPO / name).read_text()
            self.assertTrue(re.search(r"textFormat:\s*Text\.PlainText", text), name)


if __name__ == "__main__":
    unittest.main()
