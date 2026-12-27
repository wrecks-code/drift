"""drift-rescue: the rescue key ends each Drift surface whose layer holds the keyboard and restarts
its unit, and with none open does nothing. Against stand-ins for hyprctl and systemctl; the "surfaces"
are sleep processes this test starts, so nothing of the desktop is looked at or touched.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

TOOL = Path(__file__).parents[2] / "bin/drift-rescue"

HYPRCTL = """#!/bin/sh
cat "$STUBS/layers.json"
"""
SYSTEMCTL = """#!/bin/sh
echo "systemctl $*" >>"$STUBS/calls"
"""


class DriftRescue(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="drift-rescue-test-")
        self.addCleanup(self.tmp.cleanup)
        self.stubs = Path(self.tmp.name)
        for name, text in (("hyprctl", HYPRCTL), ("systemctl", SYSTEMCTL)):
            (self.stubs / name).write_text(text)
            (self.stubs / name).chmod(0o755)
        self.procs = []
        self.addCleanup(self.end_procs)

    def end_procs(self):
        for p in self.procs:
            if p.poll() is None:
                p.kill()
            p.wait()

    def surface(self):
        """A process that stands in for a surface's qs; its pid goes into the layers."""
        p = subprocess.Popen(["sleep", "60"])
        self.procs.append(p)
        return p

    def run_tool(self, layers, *args):
        (self.stubs / "layers.json").write_text(json.dumps(layers))
        env = dict(os.environ, PATH=f"{self.stubs}:{os.environ['PATH']}", STUBS=str(self.stubs))
        return subprocess.run([str(TOOL), *args], env=env, capture_output=True, text=True, timeout=10)

    def calls(self):
        f = self.stubs / "calls"
        return f.read_text().splitlines() if f.exists() else []

    @staticmethod
    def layers(*items):
        """{monitor: {levels: {level: [layer]}}} as `hyprctl layers -j` gives it, from (level, namespace, pid)."""
        levels = {str(i): [] for i in range(4)}
        for level, ns, pid in items:
            levels[str(level)].append({"address": "0x1", "x": 0, "y": 0, "w": 10, "h": 10, "namespace": ns, "pid": pid})
        return {"DP-1": {"levels": levels}}

    def gone(self, p):
        p.wait(timeout=5)
        return p.returncode == -9

    def test_a_hung_launcher_is_ended_and_its_unit_restarted(self):
        launcher, bar = self.surface(), self.surface()
        stopped = self.surface()
        os.kill(stopped.pid, 19)  # SIGSTOP: a stopped process dies of SIGKILL too
        out = self.run_tool(self.layers((2, "drift-bar", bar.pid), (3, "drift-launcher", launcher.pid),
                                        (3, "drift-overview", stopped.pid)))
        self.assertEqual(out.returncode, 0, out.stderr)
        self.assertTrue(self.gone(launcher))
        self.assertTrue(self.gone(stopped))
        self.assertIsNone(bar.poll(), "the bar's own strip holds no keyboard: it stays")
        self.assertEqual(self.calls(), ["systemctl --user restart --no-block drift-launcher.service",
                                        "systemctl --user restart --no-block drift-overview.service"])

    def test_a_bar_popout_restarts_the_bar_once(self):
        bar = self.surface()
        out = self.run_tool(self.layers((2, "drift-bar", bar.pid), (2, "drift-bar-popout", bar.pid),
                                        (2, "drift-bar-wifi", bar.pid)))
        self.assertEqual(out.returncode, 0, out.stderr)
        self.assertTrue(self.gone(bar))
        self.assertEqual(self.calls(), ["systemctl --user restart --no-block drift-bar.service"])

    def test_every_surface_that_takes_the_keyboard(self):
        names = ["drift-switcher", "drift-clipboard", "drift-power", "drift-bar-bluetooth"]
        procs = [self.surface() for _ in names]
        out = self.run_tool(self.layers(*[(3, ns, p.pid) for ns, p in zip(names, procs)]))
        self.assertEqual(out.returncode, 0, out.stderr)
        self.assertTrue(all(self.gone(p) for p in procs))
        self.assertEqual(self.calls(), [f"systemctl --user restart --no-block {u}.service"
                                        for u in ("drift-switcher", "drift-clipboard", "drift-power", "drift-bar")])

    def test_with_nothing_open_it_does_nothing(self):
        # Empty Workspace keeps the launcher on the top level without the keyboard; the dock, OSD and
        # notifications never take it; the password dialog is the rescue key's own restart.
        procs = [self.surface() for _ in range(5)]
        out = self.run_tool(self.layers((2, "drift-launcher", procs[0].pid), (2, "drift-dock", procs[1].pid),
                                        (3, "drift-osd", procs[2].pid), (3, "drift-notifications", procs[3].pid),
                                        (3, "drift-polkit", procs[4].pid), (0, "awww-daemon", procs[4].pid)))
        self.assertEqual(out.returncode, 0, out.stderr)
        self.assertTrue(all(p.poll() is None for p in procs))
        self.assertEqual(self.calls(), [])

    def test_list_ends_nothing(self):
        launcher = self.surface()
        out = self.run_tool(self.layers((3, "drift-launcher", launcher.pid)), "--list")
        self.assertEqual(out.stdout.split(), [str(launcher.pid), "drift-launcher", "drift-launcher"])
        self.assertIsNone(launcher.poll())
        self.assertEqual(self.calls(), [])

    def test_without_hyprland_it_fails_quietly(self):
        (self.stubs / "layers.json").write_text("not json")
        env = dict(os.environ, PATH=f"{self.stubs}:{os.environ['PATH']}", STUBS=str(self.stubs))
        out = subprocess.run([str(TOOL)], env=env, capture_output=True, text=True, timeout=10)
        self.assertEqual(out.returncode, 1)
        self.assertEqual(self.calls(), [])


if __name__ == "__main__":
    unittest.main()
