"""The mark that shows the welcome page at the first login (`drift install`): a new home gets it,
one that ran Drift before never does. Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import os
import subprocess
import tempfile
import unittest
from pathlib import Path

DRIFT = Path(__file__).parents[2] / "bin/drift"


class WelcomeMark(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="drift-welcome-")
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)
        self.mark = self.home / ".local/state/drift/welcome"

    def install(self):
        env = {k: v for k, v in os.environ.items() if not k.startswith("XDG_")}
        r = subprocess.run([str(DRIFT), "install"], env={**env, "DRIFT_HOME": str(self.home)}, capture_output=True, text=True, timeout=60)
        self.assertTrue((self.home / ".local/bin/drift").is_symlink(), r.stdout + r.stderr)

    def test_a_new_home_once(self):
        self.install()
        self.assertTrue(self.mark.exists())
        # Seen at the first login; an update installs again, settings.json or not.
        self.mark.unlink()
        self.install()
        self.assertFalse(self.mark.exists())

    def test_never_with_settings(self):
        (self.home / ".config/drift").mkdir(parents=True)
        (self.home / ".config/drift/settings.json").write_text('{"$version": 1}')
        self.install()
        self.assertFalse(self.mark.exists())


if __name__ == "__main__":
    unittest.main()
