"""One reader for helpers: `drift settings get` types a stored value by its default the way
kit/qs/settings.js does, and lint fails on a default written again after `||`.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

BIN = Path(__file__).parents[2] / "bin"
sys.path.insert(0, str(BIN))
from drift_lib import lint  # noqa: E402
from drift_lib.settings import typed  # noqa: E402


def get(store, *args):
    with tempfile.TemporaryDirectory() as tmp:
        f = Path(tmp) / "settings.json"
        if store is not None:
            f.write_text(json.dumps(store))
        r = subprocess.run([str(BIN / "drift"), "settings", "get", "--file", str(f), *args], capture_output=True, text=True)
    return r.returncode, r.stdout.strip()


class SettingsGet(unittest.TestCase):
    def test_after_shot_unset_stored_and_empty(self):
        self.assertEqual(get(None, "driftScreenshots", "afterShot"), (0, "copy"))
        self.assertEqual(get({"driftScreenshots": {"afterShot": "save"}}, "driftScreenshots", "afterShot"), (0, "save"))
        self.assertEqual(get({"driftScreenshots": {"afterShot": ""}}, "driftScreenshots", "afterShot"), (0, "copy"))

    def test_a_switch_as_text_is_true(self):
        self.assertEqual(get({"driftScreenshots": {"recordSound": "true"}}, "driftScreenshots", "recordSound"), (0, "true"))
        self.assertEqual(get({"driftScreenshots": {"recordSound": True}}, "driftScreenshots", "recordSound"), (0, "true"))
        self.assertEqual(get({"driftScreenshots": {"recordSound": "yes"}}, "driftScreenshots", "recordSound"), (0, "false"))
        self.assertEqual(get(None, "driftScreenshots", "recordSound"), (0, "false"))

    def test_whole_group_and_unknowns(self):
        code, out = get({"driftCalendar": {"refreshMinutes": "15"}}, "driftCalendar")
        self.assertEqual((code, json.loads(out)["refreshMinutes"]), (0, 15))
        self.assertEqual(get(None, "driftNope", "x")[0], 2)
        self.assertEqual(get(None, "driftScreenshots", "nope")[0], 2)

    def test_typed_follows_the_qml_rule(self):
        self.assertEqual(typed(3, "7"), 7)
        self.assertEqual(typed(3, "x"), 3)
        self.assertEqual(typed(3, 0), 0)
        self.assertEqual(typed(3, None), 3)
        self.assertEqual(typed(True, "false"), False)
        self.assertEqual(typed([], "a, b"), ["a", "b"])
        self.assertEqual(typed("copy", ""), "copy")


class DefaultAgainRule(unittest.TestCase):
    def test_found(self):
        for line in ["Number(conf.shiftMinutes) || 3", "conf.mode || \"copy\"", "conf.list || []", "conf.on || true"]:
            self.assertTrue(lint.DEFAULT_AGAIN.search(line), line)

    def test_logic_passes(self):
        for line in ["!conf.sound || h[\"suppress-sound\"]", "root.conf.showNetworkIcon || root.conf.showVpnIcon", "Math.round(conf.dimMinutes)"]:
            self.assertFalse(lint.DEFAULT_AGAIN.search(line), line)


if __name__ == "__main__":
    unittest.main()
