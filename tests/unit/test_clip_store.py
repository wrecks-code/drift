"""drift-clip-store (parts/clipboard): what cliphist.service runs for each copy. A copy a password
manager marks as secret (`x-kde-passwordManagerHint: secret`) stays out of the history unless "Leave
out passwords" is off; every other copy goes to `cliphist store` with the history's size. Real
wl-copy and wl-paste --watch on the tests' own headless sway, a stand-in cliphist that logs.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import importlib.util
import os
import shutil
import subprocess
import sys
import time
import unittest
from pathlib import Path

ROOT = Path(__file__).parents[2]
sys.path.insert(0, str(ROOT / "bin"))
from drift_lib import testing  # noqa: E402

STORE = ROOT / "parts/clipboard/drift-clip-store"
# How to copy a secret: --sensitive from wl-clipboard 2.3.0 (there --type x-kde-passwordManagerHint
# offers the hint as "public"); before 2.3.0 there is no --sensitive and --type marks it.
_HELP = subprocess.run(["wl-copy", "--help"], capture_output=True, text=True).stdout if shutil.which("wl-copy") else ""
SECRET_COPY = ["wl-copy", "--sensitive"] if "--sensitive" in _HELP else ["wl-copy", "--type", "x-kde-passwordManagerHint"]


def env_of(args):
    return {**os.environ, **dict(a.split("=", 1) for a in args)}


@unittest.skipUnless(shutil.which("sway") and shutil.which("wl-copy"), "sway or wl-clipboard missing (drift deps)")
class ClipStore(unittest.TestCase):
    def run_copies(self, conf=""):
        """Copies a secret and then a normal text; what reached cliphist, and its arguments."""
        with testing.temp_home({}, compositor=True) as args:
            env = env_of(args)
            home = Path(env["HOME"])
            stubs = Path(env["PATH"].split(":", 1)[0])
            (stubs / "cliphist").write_text('#!/bin/sh\n{ echo "args: $*"; cat; echo; } >>"$HOME/stored.log"\n')
            (stubs / "cliphist").chmod(0o755)
            (home / ".config/drift/clipboard-store.conf").write_text("# generated\nmax-items 42\n" + conf)
            watch = subprocess.Popen(["wl-paste", "--watch", str(STORE)], env=env)
            try:
                time.sleep(0.5)
                subprocess.run(SECRET_COPY, input=b"secret", env=env, check=True)
                time.sleep(0.8)
                subprocess.run(["wl-copy", "hello"], env=env, check=True)
                log = home / "stored.log"
                for _ in range(50):
                    if log.exists() and "hello" in log.read_text():
                        break
                    time.sleep(0.1)
                return log.read_text() if log.exists() else ""
            finally:
                watch.terminate()
                watch.wait(5)
                subprocess.run(["wl-copy", "--clear"], env=env)

    def test_secret_left_out(self):
        log = self.run_copies()
        self.assertIn("hello", log)
        self.assertNotIn("secret", log)
        self.assertIn("args: -max-items 42 store", log)

    def test_kept_when_switched_off(self):
        log = self.run_copies("leave-out-passwords false\n")
        self.assertIn("secret", log)
        self.assertIn("hello", log)


class Apply(unittest.TestCase):
    def test_files(self):
        spec = importlib.util.spec_from_file_location("clip_apply", ROOT / "parts/clipboard/apply.py")
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)
        out = mod.generate({"maxItems": 250, "leaveOutPasswords": False, "sharing": False}, None)
        self.assertEqual(set(out), set(mod.FILES))
        self.assertEqual("max-items 250\nleave-out-passwords false\n", out["clipboard-store.conf"])
        self.assertEqual("max-items 250\nleave-out-passwords true\n", mod.generate({"maxItems": 250, "leaveOutPasswords": True, "sharing": False}, None)["clipboard-store.conf"])


if __name__ == "__main__":
    unittest.main()
