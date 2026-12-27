"""`drift new drop-in`: a name the bar resolves before a drop-in (a part, the bar's own
widgets, the layout's marks) is refused with the reason, and nothing is copied.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import io
import json
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest import mock

REPO = Path(__file__).parents[2]
sys.path.insert(0, str(REPO / "bin"))
sys.dont_write_bytecode = True

from drift_lib import new  # noqa: E402


def make(folder, name="x", example=None, read=None):
    """new_drop_in(folder) into a temp widgets folder: (printed lines, what is in the folder, or what
    `read` makes of it)."""
    with tempfile.TemporaryDirectory() as tmp:
        out = io.StringIO()
        with mock.patch.object(new, "USER_WIDGETS", Path(tmp)), redirect_stdout(out):
            new.new_drop_in(folder, name, example)
        if read:
            return out.getvalue(), read(Path(tmp))
        return out.getvalue(), sorted(p.name for p in Path(tmp).iterdir())


class Names(unittest.TestCase):
    def test_a_part_is_refused(self):
        out, made = make("nextMeeting")
        self.assertIn("FAIL", out)
        self.assertIn("one of Drift's own widgets", out)
        self.assertEqual(made, [])

    def test_the_bars_own_and_the_marks_are_refused(self):
        for folder in ("tray", "workspaces", "separator", "spacer"):
            out, made = make(folder)
            self.assertIn("one of Drift's own widgets", out, folder)
            self.assertEqual(made, [], folder)

    def test_a_free_name_is_made(self):
        out, made = make("agenda")
        self.assertNotIn("FAIL", out)
        self.assertEqual(made, ["agenda"])

    def test_the_list_matches_user_widgets(self):
        qml = (REPO / "kit/qs/UserWidgets.qml").read_text()
        for name in new.BAR_IDS:
            self.assertIn(f'"{name}"', qml, name)


class Examples(unittest.TestCase):
    """`--from <example>` (docs/WIDGETS.md, Start from an example)."""

    @staticmethod
    def named(folder):
        def read(widgets):
            d = widgets / folder
            return json.loads((d / "widget.json").read_text())["name"], (d / "README.md").read_text().splitlines()[0], sorted(f.name for f in d.iterdir())
        return read

    def test_an_example_is_copied_whole_under_the_new_name(self):
        for d in sorted((REPO / "examples/widgets").iterdir()):
            _, got = make("mine", "My Own", d.name, self.named("mine"))
            self.assertEqual(got, ("My Own", "# My Own", sorted(f.name for f in d.iterdir())))

    def test_without_a_name_it_keeps_its_own(self):
        _, got = make("mine", "", "quickLinks", self.named("mine"))
        self.assertEqual(got[:2], ("Links", "# Links"))

    def test_an_unknown_example_names_the_ones_there_are(self):
        for example in ("nothing", "../../templates/drop-in", ".."):
            out, made = make("mine", "x", example)
            self.assertIn("quickLinks", out, example)
            self.assertIn("FAIL", out)
            self.assertEqual(made, [])


if __name__ == "__main__":
    unittest.main()
