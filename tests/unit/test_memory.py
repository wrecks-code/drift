"""`drift mem` and doctor's memory line: reading a unit's cgroup, the warning rule.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import io
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parents[2] / "bin"))
from drift_lib import memory  # noqa: E402

MIB = 1024 * 1024


def row(unit, total, heap=10, gpu=5):
    return {"unit": unit, "total": total, "heap": heap, "gpu": gpu, "other": 0, "up": 3600}


def doctor(rows, kind="integrated"):
    out = io.StringIO()
    with redirect_stdout(out):
        memory.check_memory(rows, kind)
    return out.getvalue()


class Cgroup(unittest.TestCase):
    def test_split(self):
        with tempfile.TemporaryDirectory() as d:
            cg = Path(d)
            (cg / "memory.current").write_text(f"{300 * MIB}\n")
            (cg / "memory.stat").write_text(f"anon {120 * MIB}\nfile {170 * MIB}\nshmem {160 * MIB}\nkernel {6 * MIB}\n")
            self.assertEqual(memory.cgroup_memory(cg), {"total": 300.0, "heap": 120.0, "gpu": 160.0, "other": 20.0})

    def test_gone(self):
        with tempfile.TemporaryDirectory() as d:
            self.assertIsNone(memory.cgroup_memory(Path(d) / "nope"))
        self.assertIsNone(memory.cgroup_memory(None))


class Rule(unittest.TestCase):
    def test_normal_is_information(self):
        out = doctor([row("drift-bar", 320), row("drift-launcher", 90)])
        self.assertIn("ok", out)
        self.assertIn("410 MiB in 2 units", out)
        self.assertNotIn("WARN", out)

    def test_far_above_normal_warns(self):
        # Launcher normal 100: the ceiling is 100 + 150 (more than twice 100).
        self.assertNotIn("WARN", doctor([row("drift-launcher", 245)]))
        self.assertIn("WARN  drift-launcher holds 260 MiB", doctor([row("drift-launcher", 260)]))
        # Bar normal 275: the ceiling is twice that.
        self.assertNotIn("WARN", doctor([row("drift-bar", 540)]))
        self.assertIn("WARN", doctor([row("drift-bar", 560)]))

    def test_unknown_unit_never_warns(self):
        self.assertNotIn("WARN", doctor([row("drift-wallpaper", 5000)]))

    def test_nothing_running_is_silent(self):
        self.assertEqual(doctor([]), "")

    def test_doubling_warns_in_both_sets(self):
        # Every normal of both sets: at it no WARN, past its ceiling (twice it, at least 150 above) a WARN.
        for kind in ("integrated", "nvidia"):
            for unit, n in memory.normals(kind).items():
                with self.subTest(kind=kind, unit=unit):
                    self.assertNotIn("WARN", doctor([row(unit, n)], kind))
                    self.assertIn("WARN", doctor([row(unit, max(2 * n, n + 150) + 1)], kind))
        # The units larger than 150 MiB warn at a plain doubling.
        self.assertIn("WARN", doctor([row("drift-launcher", 2 * 375 + 1)], "nvidia"))
        self.assertIn("WARN", doctor([row("drift-bar", 2 * 275 + 1)], "integrated"))

    def test_nvidia_set(self):
        # Readings with an NVIDIA card, every unit up 3 hours, do not warn with the NVIDIA set; the
        # integrated set warns about them.
        desktop = [row("drift-bar", 509), row("drift-notifications", 263), row("drift-launcher", 218),
                   row("drift-dock", 195), row("drift-osd", 142)]
        self.assertNotIn("WARN", doctor(desktop, "nvidia"))
        self.assertIn("WARN", doctor(desktop, "integrated"))
        self.assertIn("normals: nvidia)", doctor(desktop, "nvidia"))
        # A desktop unit that really doubles still warns.
        self.assertIn("WARN  drift-launcher", doctor([row("drift-launcher", 300)], "nvidia"))
        # Every unit with a laptop normal has a desktop one.
        self.assertLessEqual(set(memory.NORMAL), set(memory.normals("nvidia")))

    def test_unknown_kind_uses_integrated(self):
        self.assertEqual(memory.normals("unknown"), memory.NORMAL)
        self.assertIn("WARN  drift-launcher holds 260 MiB", doctor([row("drift-launcher", 260)], "unknown"))
        self.assertIn("normals: integrated, GPU unknown", doctor([row("drift-launcher", 90)], "unknown"))


def fake_drm(root, cards):
    """A /sys/class/drm look-alike: {card: (driver, {connector: status})}."""
    drm = root / "drm"
    drm.mkdir()
    for card, (driver, outputs) in cards.items():
        (root / "drivers" / driver).mkdir(parents=True, exist_ok=True)
        (drm / card / "device").mkdir(parents=True)
        (drm / card / "device" / "driver").symlink_to(root / "drivers" / driver)
        for name, status in outputs.items():
            (drm / f"{card}-{name}").mkdir()
            (drm / f"{card}-{name}" / "status").write_text(status + "\n")
    return drm


class Kind(unittest.TestCase):
    def kind(self, cards):
        with tempfile.TemporaryDirectory() as d:
            return memory.gpu_kind(fake_drm(Path(d), cards))

    def test_intel(self):
        self.assertEqual(self.kind({"card1": ("i915", {"eDP-1": "connected", "DP-1": "disconnected"})}), "integrated")
        self.assertEqual(self.kind({"card0": ("xe", {"DP-4": "connected"})}), "integrated")

    def test_nvidia(self):
        # A desktop: monitors on the NVIDIA card, the processor's own GPU idle.
        self.assertEqual(self.kind({"card0": ("amdgpu", {"HDMI-A-1": "disconnected"}),
                                    "card1": ("nvidia", {"DP-1": "connected", "DP-2": "connected"})}), "nvidia")

    def test_hybrid_laptop_renders_on_intel(self):
        self.assertEqual(self.kind({"card0": ("nvidia", {"HDMI-A-1": "disconnected"}),
                                    "card1": ("i915", {"eDP-1": "connected"})}), "integrated")

    def test_unknown(self):
        self.assertEqual(self.kind({"card0": ("amdgpu", {"DP-1": "connected"})}), "unknown")
        self.assertEqual(self.kind({"card0": ("nouveau", {"DP-1": "connected"})}), "unknown")
        self.assertEqual(self.kind({"card0": ("nvidia", {"DP-1": "connected"}),
                                    "card1": ("i915", {"eDP-1": "connected"})}), "unknown")
        self.assertEqual(self.kind({"card0": ("i915", {"eDP-1": "disconnected"})}), "unknown")
        self.assertEqual(memory.gpu_kind(Path("/nonexistent/drm")), "unknown")


if __name__ == "__main__":
    unittest.main()
