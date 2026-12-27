"""The live-file rule (bin/drift_lib/lint.py): a watched file read again with
FileView.reload() fails unless it says why. Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import sys
import unittest
from pathlib import Path

BIN = Path(__file__).parents[2] / "bin"
sys.path.insert(0, str(BIN))
from drift_lib import lint  # noqa: E402


class LiveRule(unittest.TestCase):
    def test_reload_on_change_is_found(self):
        for line in ["onFileChanged: reload()", "        onFileChanged:   pinsFile.reload()"]:
            self.assertTrue(lint.RELOAD_ON_CHANGE.search(line), line)

    def test_other_handlers_pass(self):
        for line in ["onFileChanged: root.take()", "onFileChanged: live.take()", "onLoaded: reload()", "Component.onCompleted: file.reload()"]:
            self.assertFalse(lint.RELOAD_ON_CHANGE.search(line), line)

    def test_exempt_needs_the_live_kind(self):
        lines = ["onFileChanged: reload() // live-exempt: not moved yet", "onFileChanged: reload() // scroll-exempt: wrong kind"]
        self.assertTrue(lint.exempt(lines, 0, False, "live"))
        self.assertFalse(lint.exempt(lines, 1, False, "live"))

    def test_a_watch_or_a_poll_outside_livefile_fails(self):
        # a FileView watching its file itself, a Timer reading one again; /proc and /sys pass.
        hits = lint.live_file_hits("""Item {
    FileView {
        id: own
        path: Paths.runtime + "/x"
        watchChanges: true
        onFileChanged: run()
    }
    FileView { id: polled; path: root.file }
    FileView { id: stat; path: "/proc/stat" }
    Timer {
        onTriggered: {
            polled.reload();
            stat.reload();
        }
    }
    Component.onCompleted: polled.reload()
}""".splitlines())
        self.assertEqual(sorted(hits), [4, 11])


class PartFolders(unittest.TestCase):
    def test_a_path_into_another_parts_folder_is_a_use(self):
        found = [m.group(1) or m.group(2) for m in lint.PART_FOLDER.finditer(
            'p: Paths.state + "/updates/system.json"\nStateDir {\n    id: s\n    part: "bar"\n}\nq: Paths.state + "/bar"')]
        self.assertEqual(found, ["updates", "bar"])
        self.assertEqual(lint.RUNTIME_FOLDER.search('RuntimeDir {\n    id: d\n    name: "record"\n}').group(1), "record")
        self.assertEqual(lint.helper_owners({"screenshots": {"id": "screenshots", "files": {"bin/drift-record": "x"}}}), {"drift-record": "screenshots"})


if __name__ == "__main__":
    unittest.main()
