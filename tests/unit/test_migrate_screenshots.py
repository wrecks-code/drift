"""`drift migrate`: the screenshot and recording settings move from the Privacy Indicator's store to
the Screenshots page's, with the values the user picked; the indicator's own stay."""
import io
import json
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path

ROOT = Path(__file__).parents[2]
sys.path.insert(0, str(ROOT / "bin"))
from drift_lib import migrate  # noqa: E402
from drift_lib.registry import registry  # noqa: E402


class ScreenshotKeys(unittest.TestCase):
    def test_the_values_move_to_the_screenshots_store(self):
        with tempfile.TemporaryDirectory() as tmp:
            f = Path(tmp) / "settings.json"
            f.write_text(json.dumps({"$version": 1, "driftPrivacyIndicator": {"style": "word", "afterShot": "both", "recordSound": True}}))
            with redirect_stdout(io.StringIO()):
                migrate.key_migrations(registry(), f, Path(tmp) / "versions")
            store = json.loads(f.read_text())
            self.assertEqual(store["driftPrivacyIndicator"], {"style": "word"})
            self.assertEqual(store["driftScreenshots"], {"afterShot": "both", "recordSound": True})


if __name__ == "__main__":
    unittest.main()
