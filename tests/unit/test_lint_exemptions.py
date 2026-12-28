"""Exemptions and the rules they excuse (bin/drift_lib/lint.py): an exemption needs a reason
and must excuse something; the motion rule holds per animation; a size property of a file's own is
a size; lint reads the repo only, `drift doctor` the user's drop-ins.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import json
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

BIN = Path(__file__).parents[2] / "bin"
sys.path.insert(0, str(BIN))
from drift_lib import common, doctor, lint  # noqa: E402


def reported(fn, *args, at="FAIL"):
    out = []
    with mock.patch.object(lint, "report", lambda level, msg: out.append((level, msg))), \
            mock.patch.object(doctor, "report", lambda level, msg: out.append((level, msg))), \
            mock.patch.object(lint, "rel", lambda f: str(f)):
        fn(*args)
    return [m for level, m in out if level == at]


class Exemptions(unittest.TestCase):
    def test_marks_and_what_they_cover(self):
        lines = ['color: "white" // colour-exempt: a dot', "// colour-exempt: a cut", "// more words", 'c.fillStyle = "#000"',
                 'color: "black" // colour-exempt', "// colour-exempt-file: a test card"]
        covers, whole, bare = lint.exempt_marks(lines, "colour")
        self.assertEqual(covers, {0: 0, 3: 1, 4: 4})
        self.assertEqual(whole, 5)
        self.assertEqual(bare, [4])
        self.assertEqual(lint.exempt_marks(lines, "size"), ({}, None, []))

    def test_a_bare_mark_fails(self):
        out = reported(lint.report_exempt, "f.qml", ["size: 22 // size-exempt"], "size", {0: "a literal size"})
        self.assertEqual(len(out), 1)
        self.assertIn("without a reason", out[0])

    def test_a_mark_that_excuses_nothing_fails(self):
        out = reported(lint.report_exempt, "f.qml", ["interval: 400 // motion-exempt: a timer"], "motion", {})
        self.assertEqual(len(out), 1)
        self.assertIn("excuses nothing", out[0])
        out = reported(lint.report_exempt, "f.qml", ["// size-exempt-file: old", "width: 3"], "size", {})
        self.assertIn("this file", out[0])

    def test_a_used_mark_passes_and_an_unexcused_hit_fails(self):
        lines = ["size: 22 // size-exempt: an app icon", "radius: 4"]
        out = reported(lint.report_exempt, "f.qml", lines, "size", {0: "a", 1: "b"})
        self.assertEqual(out, ["f.qml:2: b"])


class Motion(unittest.TestCase):
    def hits(self, text):
        return lint.motion_hits(text.splitlines())

    def test_each_animation_asks_for_itself(self):
        hits = self.hits("""Item {
    NumberAnimation { id: a; duration: M.reduced(cfg) ? 0 : M.ms(cfg, 200) }
    NumberAnimation { id: b; duration: M.ms(cfg, 200) }
}""")
        self.assertEqual(list(hits), [2])
        self.assertEqual(len(self.hits("Item {\n    NumberAnimation on x { duration: 250 }\n}")[1]), 2)

    def test_around_it_or_where_code_starts_it(self):
        self.assertEqual(self.hits("""Item {
    SequentialAnimation {
        running: !M.reduced(cfg)
        NumberAnimation { duration: M.ms(cfg, 40) }
    }
    NumberAnimation {
        id: shake
        duration: M.ms(cfg, 40)
    }
    function failed() {
        if (!M.reduced(cfg))
            shake.restart();
    }
}"""), {})

    def test_a_behavior_needs_a_token_in_its_own_block(self):
        hits = self.hits("""Item {
    Behavior on opacity {
        NumberAnimation { duration: M.microMs(cfg) }
    }
    Behavior on y {
        NumberAnimation { duration: 200 }
    }
    property real z: M.speed(cfg)
}""")
        self.assertIn(4, hits)
        self.assertIn(5, hits)
        self.assertNotIn(1, hits)

    def test_a_transition_that_moves_takes_the_move_token(self):
        # Rows displaced in a list slid with "Reduce motion".
        hits = self.hits("""ListView {
    displaced: Transition {
        NumberAnimation {
            properties: "y"
            duration: M.microMs(cfg)
        }
    }
    add: Transition {
        NumberAnimation { property: "opacity"; duration: M.microMs(cfg) }
    }
    move: Transition {
        NumberAnimation { properties: "x,y"; duration: M.moveMs(cfg) }
    }
}""")
        self.assertEqual(list(hits), [2])


class Sizes(unittest.TestCase):
    def test_own_size_properties(self):
        for line in ["readonly property int gap: 18", "property real innerPadding: 8", "readonly property int pillGap: 2",
                     "readonly property real lineGap: 5", "property int cardRadius: 12", "readonly property real gapTop: x ? 16 * s : 0"]:
            self.assertTrue(lint.size_literal(line), line)
        for line in ["readonly property int gap: Sizes.spaceL", "readonly property real cornerScale: conf.cornerRounding / 100",
                     "property int count: 18", "readonly property real innerGap: look.pillGapSM"]:
            self.assertFalse(lint.size_literal(line), line)


class DropIns(unittest.TestCase):
    def test_lint_leaves_them_doctor_checks_them(self):
        with tempfile.TemporaryDirectory() as d:
            broken = Path(d) / "broken"
            broken.mkdir()
            (broken / "Widget.qml").write_text('Item {\n    Text { text: "x" }\n}\n')
            with mock.patch.object(lint, "USER_WIDGETS", Path(d), create=True):
                self.assertNotIn("USER_WIDGETS", lint.lint_pill_text.__code__.co_names)
            before = common.fails
            out = reported(doctor.check_drop_ins, Path(d))
            self.assertEqual(len(out), 1, out)
            self.assertIn("Text in a bar pill", out[0])
            common.fails = before

    def test_doctor_names_a_missing_program_and_its_widget(self):
        with tempfile.TemporaryDirectory() as d:
            for name, needs in (("prices", ["sh", "no-such-program"]), ("plain", ["sh"])):
                (Path(d) / name).mkdir()
                (Path(d) / name / "widget.json").write_text(json.dumps({"name": name.title(), "needs": needs}))
            out = reported(doctor.check_drop_ins, Path(d), at="WARN")
            self.assertEqual(len(out), 1, out)
            self.assertIn("drop-in Prices", out[0])
            self.assertIn("needs no-such-program, which is not installed", out[0])
            self.assertEqual(reported(doctor.check_drop_ins, Path(d)), [])


if __name__ == "__main__":
    unittest.main()


class ExemptionRatchet(unittest.TestCase):
    """Every way to be excused is counted per kind and never more than the kept numbers."""

    def test_counts_marks_in_comments_not_a_rules_own_text(self):
        files = [("a.qml", 'width: 36 // size-exempt: a row\ncolor: "x" // colour-exempt: a dot\n// size-exempt-file: a card\n'),
                 ("b.lua", "-- registry-exempt: one key\n"),
                 ("c.py", 'msg = "mark it `// size-exempt: <why>`"  # size-exempt: <why>\nx = "size-exempt"\n')]
        # The file mark counts the three lines of its file.
        self.assertEqual(lint.exemption_counts(files), {"colour": 1, "registry": 1, "size": 4})

    def test_the_other_marks_count_too(self):
        files = [("a.qml", "// popout-root: one Item\nItem {\n    // api: drift reload\n    function f() {}\n}\n"),
                 ("b.qml", "// Stand-in only: fake\nItem {}\n")]
        self.assertEqual(lint.exemption_counts(files), {"api": 1, "popout-root": 1, "stand-in": 1})

    def test_more_than_kept_fails_fewer_warns(self):
        problems = lint.exemption_problems({"size": 5, "colour": 1, "motion": 2}, {"size": 4, "colour": 3, "motion": 2})
        self.assertEqual([(level, msg.split(" ")[1]) for level, msg in problems], [("WARN", "`colour-exempt`,"), ("FAIL", "`size-exempt`,")])

    def test_a_new_kind_has_none_kept(self):
        self.assertEqual([level for level, _ in lint.exemption_problems({"wait": 1}, {})], ["FAIL"])

    def test_the_repo_is_at_its_kept_numbers(self):
        self.assertEqual(lint.exemption_problems(*self._repo()), [])

    @staticmethod
    def _repo():
        return lint.repo_exemption_counts(lint.registry()), common.load_json(lint.EXEMPTIONS_KEPT)[0]
