"""The tests' own compositor: `temp_home(compositor=True)` points WAYLAND_DISPLAY at a headless
sway of its own, never at the session's display, and ends it afterwards; without sway the suite
fails instead of skipping its window compile checks. Every other suite stays offscreen.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import shutil
import sys
import time
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).parents[2] / "bin"))
from drift_lib import common, testing  # noqa: E402


def display_of(env):
    return dict(a.split("=", 1) for a in env)


class HeadlessSway(unittest.TestCase):
    @unittest.skipUnless(shutil.which("sway"), "sway missing (drift deps)")
    def test_own_socket_and_gone_after(self):
        with mock.patch.dict("os.environ", {"WAYLAND_DISPLAY": "wayland-1", "DISPLAY": ":0"}):
            with testing.temp_home({}, compositor=True) as env:
                d = display_of(env)
                home = d["HOME"]
                sock = Path(d["WAYLAND_DISPLAY"])
                self.assertTrue(sock.is_absolute() and str(sock).startswith(home), sock)
                self.assertTrue(sock.is_socket())
                self.assertEqual((d["QT_QPA_PLATFORM"], d["DISPLAY"]), ("wayland", ""))
                # Its sockets only in its own runtime dir; no Xwayland, so no X display taken.
                self.assertEqual("xwayland disable\n", (Path(home) / "sway.conf").read_text())
                # sway names its IPC socket after its pid.
                for _ in range(200):
                    ipc = next(sock.parent.glob("sway-ipc.*.sock"), None)
                    if ipc:
                        break
                    time.sleep(0.01)
                pid = ipc.name.split(".")[2]
                self.assertTrue(Path(f"/proc/{pid}").exists())
            self.assertFalse(Path(f"/proc/{pid}").exists(), "sway still running")
            self.assertFalse(sock.exists())

    def test_offscreen_without_compositor(self):
        with mock.patch.dict("os.environ", {"WAYLAND_DISPLAY": "wayland-1"}):
            with testing.temp_home({}) as env:
                d = display_of(env)
                self.assertEqual(d["QT_QPA_PLATFORM"], "offscreen")
                self.assertEqual(d["WAYLAND_DISPLAY"], d["HOME"] + "/no-wayland")

    def test_no_sway_fails_and_stays_off_the_session(self):
        real = shutil.which
        before = common.fails
        with mock.patch.object(testing.shutil, "which", lambda n, *a, **k: None if n == "sway" else real(n, *a, **k)), \
                mock.patch.object(testing, "report") as rep:
            with testing.temp_home({}, compositor=True) as env:
                d = display_of(env)
        self.assertEqual(common.fails, before)
        self.assertEqual(rep.call_args[0][0], "FAIL")
        self.assertIn("sway missing", rep.call_args[0][1])
        self.assertEqual(d["WAYLAND_DISPLAY"], d["HOME"] + "/no-wayland")


if __name__ == "__main__":
    unittest.main()
