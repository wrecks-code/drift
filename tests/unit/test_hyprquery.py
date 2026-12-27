"""HyprQuery talks to Hyprland's request socket without a process: tests/qml/hyprquery
headless against a fake socket (tests/qml/hyprquery/fake_hypr.py): a burst is one request,
replies in pieces, a reply that never ends, two at once, an unknown request, no socket. And
tests/qml/hyprquery/names.qml: Quickshell's own workspace ids at -1, and the
bar, the dock and the window title still right.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import os
import shutil
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path

ROOT = Path(__file__).parents[2]
HERE = ROOT / "tests/qml/hyprquery"


@unittest.skipUnless(shutil.which("qs"), "needs qs")
class HyprQuerySocket(unittest.TestCase):
    def run_shell(self, qml, mode=(), links=()):
        """Runs tests/qml/hyprquery/<qml> as a shell against fake_hypr.py; (log, requests)."""
        # A unix socket path must stay under 108 bytes: a short folder in /tmp.
        with tempfile.TemporaryDirectory(prefix="dhq-", dir="/tmp" if os.path.isdir("/tmp") else None) as tmp:
            shell = Path(tmp) / "shell"
            shell.mkdir()
            shutil.copy(HERE / qml, shell / "shell.qml")
            (shell / "kit").symlink_to(ROOT / "kit")
            for name, target in links:
                (shell / name).symlink_to(ROOT / target)
            sock = Path(tmp) / "hypr/sig/.socket.sock"
            fake = subprocess.Popen([sys.executable, "-I", str(HERE / "fake_hypr.py"), str(sock), *mode], stdout=subprocess.PIPE, text=True)
            try:
                self.assertEqual(fake.stdout.readline().strip(), "READY")
                env = {k: v for k, v in os.environ.items() if k not in ("WAYLAND_DISPLAY", "DISPLAY", "DRIFT_HYPR_SOCKET")}
                env.update({"QT_QPA_PLATFORM": "offscreen", "XDG_RUNTIME_DIR": tmp, "HYPRLAND_INSTANCE_SIGNATURE": "sig"})
                p = subprocess.run(["qs", "-p", str(shell / "shell.qml")], env=env, capture_output=True, text=True, timeout=60)
            finally:
                fake.terminate()
                out, _ = fake.communicate(timeout=5)
            log = p.stdout + p.stderr
            self.assertIn("DRIFT-TEST RESULT pass=", log, log[-2000:])
            self.assertNotIn("FAIL ", log, "\n".join(l for l in log.splitlines() if "FAIL" in l or "rror" in l))
            self.assertEqual(p.returncode, 0, log[-2000:])
            return log, [l[len("REQUEST "):] for l in out.splitlines() if l.startswith("REQUEST ")]

    def test_against_a_fake_socket(self):
        log, requests = self.run_shell("shell.qml")
        # Only the unknown request is closed by the other side; a whole answer is closed by us.
        self.assertEqual(log.count("PeerClosedError"), 1, "a whole answer must be closed by us, not logged as an error")
        self.assertEqual(log.count("PASS "), 13, log[-2000:])
        self.assertEqual(requests[0], "[[BATCH]]j/monitors;j/workspaces", requests)
        self.assertIn("j/workspaces", requests)

    def test_quickshell_workspace_ids_at_minus_one(self):
        log, _ = self.run_shell("names.qml", ["renamed"], [("watch.js", "surfaces/dock/watch.js"), ("workspaces.js", "surfaces/bar/bar/workspaces.js")])
        self.assertEqual(log.count("PASS "), 11, log[-3000:])

if __name__ == "__main__":
    unittest.main()
