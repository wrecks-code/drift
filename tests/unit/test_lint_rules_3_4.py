"""Rules 3 and 4 of "One way each" and the motion rule's holes (bin/drift_lib/lint.py):
a list over data that changes takes a keyed model (in the kit only one whose rows animate), a window
builds on an owner in its own file or the file that loads it, a timing has no number of its own,
M.stateMs is a token.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import sys
import unittest
from pathlib import Path

BIN = Path(__file__).parents[2] / "bin"
sys.path.insert(0, str(BIN))
from drift_lib import lint  # noqa: E402


class RowsByData(unittest.TestCase):
    def hits(self, text, keyed=None, every=False):
        return sorted(lint.model_hits(text.splitlines(), keyed or {"Notifs": {"popups"}}, every))

    def test_an_array_under_animated_rows_fails(self):
        self.assertEqual(self.hits("""Item {
    Repeater {
        model: root.groups
        delegate: Item { Appear { id: a } }
    }
    Repeater {
        model: page.rows.filter(r => r.on)
        DriftReveal { }
    }
}"""), [1, 5])

    def test_keyed_models_and_still_rows_pass(self):
        self.assertEqual(self.hits("""Item {
    KeyedModel { id: rows; source: root.list }
    Repeater { model: rows; delegate: Item { Appear { } } }
    Repeater { model: Notifs.popups; delegate: Item { Fold { } } }
    Repeater { model: KeyedModel { source: root.ids }
        DriftReveal { } }
    Repeater { model: root.plain; delegate: Item { } }
    Repeater {
        model: root.outer
        delegate: Item {
            Repeater { model: rows; delegate: Item { Appear { } } }
        }
    }
}"""), [])


    def test_in_a_surface_every_list_over_data_fails(self):
        self.assertEqual(self.hits("""import "kinds.js" as C
Item {
    readonly property var modes: ["a", "b"]
    property int cols: 3
    Repeater { model: root.plain; delegate: Item { } }
    Repeater { model: card.items.slice(0, 6); delegate: Item { } }
    Repeater { model: ["x", "y"]; delegate: Item { } }
    Repeater { model: 4; delegate: Item { } }
    Repeater { model: root.wins.length; delegate: Item { } }
    Repeater { model: Math.min(root.wins.length, 3); delegate: Item { } }
    Repeater { model: root.modes; delegate: Item { } }
    Repeater { model: root.cols; delegate: Item { } }
    Repeater { model: C.KINDS; delegate: Item { } }
    Repeater { model: C.zones.filter(z => z !== "x"); delegate: Item { } }
    Repeater { model: Other.zones; delegate: Item { } }
}""", every=True), [4, 5, 14])


class Windows(unittest.TestCase):
    def hits(self, files, name):
        texts = {Path(n): t for n, t in files.items()}
        return sorted(lint.window_hits(Path(name), texts))

    def test_an_owner_in_a_neighbour_or_a_comment_does_not_count(self):
        files = {
            "kit/qs/TipWindow.qml": "// not a SurfaceState\nPopupWindow {\n}",
            "kit/qs/SurfaceState.qml": "OverlayOwner {\n}",
        }
        self.assertEqual(self.hits(files, "kit/qs/TipWindow.qml"), [1])

    def test_an_owner_in_its_file_or_in_the_file_that_loads_it_passes(self):
        files = {
            "a/Panel.qml": "PanelWindow {\n    SurfaceState { id: st }\n}",
            "b/LauncherWindow.qml": "PanelWindow {\n}",
            "b/Launcher.qml": "Scope {\n    SurfaceState { id: st }\n    LauncherWindow { }\n}",
        }
        self.assertEqual(self.hits(files, "a/Panel.qml"), [])
        self.assertEqual(self.hits(files, "b/LauncherWindow.qml"), [])

    def test_a_state_file_beside_it_that_it_loads_passes(self):
        files = {
            "c/Osd.qml": "Scope {\n    OsdState { id: st }\n    PanelWindow {\n    }\n}",
            "c/OsdState.qml": "SurfaceState {\n}",
            "d/Other.qml": "Scope {\n    PanelWindow {\n    }\n}",
            "d/OtherState.qml": "SurfaceState {\n}",
        }
        self.assertEqual(self.hits(files, "c/Osd.qml"), [])
        self.assertEqual(self.hits(files, "d/Other.qml"), [1])

    def test_a_window_loaded_by_a_file_built_on_the_state_passes(self):
        files = {
            "e/LauncherState.qml": "SurfaceState {\n}",
            "e/Launcher.qml": "LauncherState {\n    Variants {\n        LauncherWindow { }\n    }\n}",
            "e/LauncherWindow.qml": "PanelWindow {\n}",
        }
        self.assertEqual(self.hits(files, "e/LauncherWindow.qml"), [])


class Timings(unittest.TestCase):
    def hits(self, text):
        return {i: m for i, m in lint.motion_hits(text.splitlines()).items() if any("fixed duration" in x for x in m)}

    def test_a_number_anywhere_in_the_expression_fails(self):
        self.assertEqual(sorted(self.hits("""Item {
    NumberAnimation { duration: tm.rare ? 1100 : 800 }
    PauseAnimation { duration: 120 }
    NumberAnimation { duration: M.ms(cfg, 200) }
    NumberAnimation { duration: Math.round(M.microMs(cfg) / 2) }
    NumberAnimation { duration: M.reduced(cfg) ? 0 : M.microMs(cfg) }
}""")), [1, 2])

    def test_state_ms_is_a_token(self):
        hits = lint.motion_hits("""Item {
    Behavior on color {
        ColorAnimation { duration: M.stateMs(cfg) }
    }
}""".splitlines())
        self.assertEqual(hits, {})


if __name__ == "__main__":
    unittest.main()
