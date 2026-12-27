"""Third-party notices (bin/drift_lib/lint_notice.py). Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import sys
import unittest
from pathlib import Path

# Split, so that lint does not read this file as somebody else's.
C = "Copy" + "right"

sys.path.insert(0, str(Path(__file__).parents[2] / "bin"))
from drift_lib import lint_notice as N  # noqa: E402


class Notice(unittest.TestCase):
    def test_own_code_needs_no_line(self):
        self.assertEqual(N.problems({"kit/qs/Ui.qml": "import QtQuick\n", "LICENSE": C + " (c" + ") 2026 x"}, ""), [])

    def test_what_needs_one(self):
        for name, head in (("kit/services/lib/x.js", ""), ("kit/x.js", "/* (c" + ") 2013 Somebody */"), ("kit/y.js", "// " + C + " ©" + " 2019 A"),
                           ("kit/z.js", "// Modelled " + "on SomeShell (MIT)'s service"), ("surfaces/a/ping.wav", ""), ("docs/a.png", "")):
            found = N.problems({name: head}, "nothing named here")
            self.assertEqual(len(found), 1, name)
            self.assertIn(name, found[0])
            self.assertEqual(N.problems({name: head}, f"- `{name}`: from there"), [], name)

    def test_a_folder_names_what_is_in_it(self):
        self.assertEqual(N.problems({"docs/logo/a.svg": "", "docs/logo/png/b.png": ""}, "`docs/logo/`: ours"), [])
        self.assertEqual(len(N.problems({"docs/logo2/a.svg": "", "docs/logo/a.svg": ""}, "`docs/logo/`: ours")), 1)

    def test_a_named_file_that_is_gone(self):
        self.assertEqual(N.problems({}, "`kit/gone.js` and `docs/gone/`"),
                         ["NOTICE.md: names docs/gone/, which is not in the tree", "NOTICE.md: names kit/gone.js, which is not in the tree"])


if __name__ == "__main__":
    unittest.main()
