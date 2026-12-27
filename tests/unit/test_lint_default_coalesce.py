"""The `??` default rule (bin/drift_lib/lint.py): a default written again after `??` on a
settings read fails; DS.read(<store>, <defaults.js>) has the one default.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import sys
import unittest
from pathlib import Path

BIN = Path(__file__).parents[2] / "bin"
sys.path.insert(0, str(BIN))
from drift_lib import lint  # noqa: E402


class DefaultCoalesce(unittest.TestCase):
    def hits(self, text):
        return sorted(lint.default_coalesce_hits(text.splitlines()))

    def test_a_default_after_a_settings_read_fails(self):
        self.assertEqual(self.hits("""Item {
    readonly property int blur: DriftSettings.store("driftHypr").blur ?? 2
    readonly property var disks: conf.drives ?? ""
    readonly property bool on: conf?.shown ?? true
    readonly property var x: DriftSettings.store('driftBar')?.items ?? []
}"""), [1, 2, 3, 4])

    def test_reads_through_ds_and_other_fallbacks_pass(self):
        self.assertEqual(self.hits("""Item {
    readonly property int blur: DS.read(DriftSettings.store("driftHypr"), HyprD.defaults).blur
    width: parent?.width ?? 0
    current: Audio.sink?.name ?? ""
    // conf.x ?? 3 in a comment
}"""), [])


if __name__ == "__main__":
    unittest.main()
