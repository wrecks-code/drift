"""The login session's scripts: drift-session (what starts) and the "Hyprland (Drift)" entry,
with stand-ins for every system command. Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import json
import os
import subprocess
import tempfile
import time
import unittest
from pathlib import Path

BIN = Path(__file__).parents[2] / "bin"

LOG = 'echo "${0##*/} $*" >>"$HOME/calls.log"'


class Sandbox(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="drift-session-")
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)
        self.stubs = self.home / "stubs"
        self.stubs.mkdir()
        self.env = {"HOME": str(self.home), "PATH": f"{self.stubs}:/usr/bin:/bin", "XDG_RUNTIME_DIR": str(self.home / "run")}

    def stub(self, name, text=""):
        path = self.stubs / name
        path.write_text(f"#!/bin/sh\n{LOG}\n{text}\n")
        path.chmod(0o755)

    def calls(self):
        log = self.home / "calls.log"
        return log.read_text().splitlines() if log.exists() else []

    def write(self, rel, text):
        path = self.home / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)
        return path


class Session(Sandbox):
    def setUp(self):
        super().setUp()
        for name in ("dbus-update-activation-environment", "systemd-cat", "playerctld"):
            self.stub(name)

    def run_session(self):
        r = subprocess.run([str(BIN / "drift-session")], env=self.env, capture_output=True, text=True, timeout=20)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)

    def test_starts_the_session(self):
        self.stub("systemctl", 'case "$*" in *is-active*) exit 3 ;; esac')
        self.run_session()
        self.assertEqual(self.calls(), [
            "systemctl --user -q is-active graphical-session.target",
            "systemctl --user reset-failed drift-* cliphist.service",
            "dbus-update-activation-environment --systemd --all",
            "systemctl --user start drift-session.target",
            "systemd-cat -t drift-session -p info",
        ])

    def test_the_welcome_page_comes_once(self):
        self.stub("systemctl", 'case "$*" in *is-active*) exit 3 ;; esac')
        mark = self.write(".local/state/drift/welcome", "")
        drift = self.write(".local/bin/drift", f"#!/bin/sh\n{LOG}\nexit 1\n")
        drift.chmod(0o755)
        self.run_session()
        self.assertTrue(mark.exists(), "the window did not open: again at the next login")
        drift.write_text(f"#!/bin/sh\n{LOG}\n")
        self.run_session()
        self.assertFalse(mark.exists())
        self.run_session()
        self.assertEqual(self.calls().count("drift settings welcome"), 2)

    def test_no_welcome_page_without_the_mark(self):
        self.stub("systemctl", 'case "$*" in *is-active*) exit 3 ;; esac')
        self.write(".local/bin/drift", f"#!/bin/sh\n{LOG}\n").chmod(0o755)
        self.run_session()
        self.assertNotIn("drift settings welcome", self.calls())

    def hyprland(self, graphical_since):
        """This Hyprland: a lock file naming a process that started just now (the test itself), and
        graphical-session.target active since `graphical_since` seconds from now."""
        sig = "abc_1"
        self.env["HYPRLAND_INSTANCE_SIGNATURE"] = sig
        self.write(f"run/hypr/{sig}/hyprland.lock", f"{os.getpid()}\nwayland-1\n")
        since = int(time.time()) + graphical_since
        self.stub("systemctl", f'case "$*" in *show*ActiveEnterTimestamp*) echo @{since} ;; esac')

    def test_leaves_its_own_session_running(self):
        # drift-session run again inside the same Hyprland: the target came up after it, nothing stops.
        self.hyprland(graphical_since=0)
        self.run_session()
        self.assertFalse([c for c in self.calls() if " stop " in c or "unset-environment" in c], self.calls())
        self.assertIn("systemctl --user reset-failed drift-* cliphist.service", self.calls())
        self.assertIn("systemctl --user start drift-session.target", self.calls())

    def test_leaves_it_when_it_cant_tell(self):
        self.hyprland(graphical_since=-3600)
        (self.home / "run/hypr/abc_1/hyprland.lock").unlink()
        self.run_session()
        self.assertFalse([c for c in self.calls() if " stop " in c], self.calls())

    def test_stops_a_session_left_from_before(self):
        # Hyprland crashed an hour ago: graphical-session.target is still active from then.
        self.hyprland(graphical_since=-3600)
        self.run_session()
        calls = [c for c in self.calls() if not c.startswith("systemd-cat")]
        self.assertEqual(calls[:3], [
            "systemctl --user -q is-active graphical-session.target",
            "systemctl --user show --timestamp=unix -p ActiveEnterTimestamp --value graphical-session.target",
            "systemctl --user stop graphical-session.target",
        ])
        self.assertTrue(calls[3].startswith("systemctl --user unset-environment WAYLAND_DISPLAY "), calls[3])
        self.assertEqual(calls[4:], ["systemctl --user reset-failed drift-* cliphist.service",
                                     "dbus-update-activation-environment --systemd --all", "systemctl --user start drift-session.target"])
        self.assertIn("systemd-cat -t drift-session -p warning", self.calls())

    def test_stop_ends_the_session_and_its_variables(self):
        self.stub("systemctl")
        r = subprocess.run([str(BIN / "drift-session"), "stop"], env=self.env, capture_output=True, text=True, timeout=20)
        self.assertEqual(r.returncode, 0, r.stderr)
        calls = self.calls()
        self.assertEqual(calls[0], "systemctl --user --no-block stop graphical-session.target")
        unset = calls[1].split()
        self.assertEqual(unset[:3], ["systemctl", "--user", "unset-environment"])
        self.assertLessEqual({"WAYLAND_DISPLAY", "DISPLAY", "HYPRLAND_INSTANCE_SIGNATURE", "XDG_CURRENT_DESKTOP"}, set(unset[3:]))
        self.assertNotIn("PATH", unset)
        self.assertEqual(len(calls), 2)

    def test_every_drift_unit_hangs_on_the_session_target(self):
        # A GNOME login starts graphical-session.target: no Drift unit may hang on it.
        units = BIN.parent / "systemd"
        target = (units / "drift-session.target").read_text()
        self.assertIn("\nBindsTo=graphical-session.target\n", target)
        self.assertIn("\nAfter=graphical-session.target\n", target)
        for u in sorted(units.glob("*.service")):
            text = u.read_text()
            lines = [l for l in text.splitlines() if not l.startswith("#")]
            self.assertFalse([l for l in lines if "graphical-session" in l], u.name)
            self.assertIn("PartOf=drift-session.target", lines, u.name)
            if "[Install]" in lines:
                self.assertIn("WantedBy=drift-session.target", lines, u.name)

    def test_says_when_the_target_fails(self):
        self.stub("systemctl", 'case "$*" in *is-active*) exit 3 ;; *drift-session.target*) exit 1 ;; esac')
        r = subprocess.run([str(BIN / "drift-session")], env=self.env, capture_output=True, text=True, timeout=20)
        self.assertEqual(r.returncode, 1)
        self.assertIn("systemd-cat -t drift-session -p err", self.calls())

    def test_session_file_starts_the_wrapper(self):
        desktop = (BIN.parent / "session/hyprland-drift.desktop").read_text()
        self.assertIn("Name=Hyprland (Drift)\n", desktop)
        self.assertIn("Exec=start-hyprland-drift\n", desktop)
        self.assertIn("DesktopNames=Hyprland\n", desktop)
        wrapper = (BIN.parent / "session/start-hyprland-drift").read_text()
        self.assertIn("\nexec start-hyprland ", wrapper)


if __name__ == "__main__":
    unittest.main()
