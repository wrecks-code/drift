"""Programs found where the distro or a build from source put them (/usr/bin on Arch, /usr/local/bin
for Hyprland, hypridle and hyprlock on the Ubuntu laptop): units name them without a path, doctor
looks where systemd does. Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import os
import re
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).parents[2]


class Resolve(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="drift-paths-")
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        home = self.root / "home"
        old = {k: os.environ.get(k) for k in ("DRIFT_HOME", "DRIFT_SEARCH_PATH")}
        self.addCleanup(lambda: [os.environ.pop(k, None) if v is None else os.environ.__setitem__(k, v) for k, v in old.items()])
        os.environ["DRIFT_HOME"] = str(home)
        self.search = f"{self.root}/usr/local/bin:{self.root}/usr/bin"
        os.environ["DRIFT_SEARCH_PATH"] = self.search
        sys.path.insert(0, str(REPO / "bin"))
        self.addCleanup(sys.path.remove, str(REPO / "bin"))
        self.forget()
        self.addCleanup(self.forget)
        from drift_lib import doctor
        self.doctor = doctor
        self.units = home / ".config/systemd/user"
        self.units.mkdir(parents=True)

    def forget(self):
        """drift_lib reads DRIFT_HOME on import: a fresh import here, none left for other tests."""
        for name in [m for m in sys.modules if m.startswith("drift_lib")]:
            del sys.modules[name]

    def program(self, where, name):
        path = self.root / where.lstrip("/") / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text("#!/bin/sh\n")
        path.chmod(0o755)
        return path

    def link(self, unit):
        (self.units / unit).symlink_to(REPO / "systemd" / unit)

    def test_a_program_only_in_usr_local_bin(self):
        built = self.program("/usr/local/bin", "hypridle")
        self.assertEqual(self.doctor.resolve("hypridle", self.search), built)
        self.assertIsNone(self.doctor.resolve("hyprlock", self.search))

    def test_usr_local_comes_first_like_in_systemd(self):
        self.program("/usr/bin", "qs")
        built = self.program("/usr/local/bin", "qs")
        self.assertEqual(self.doctor.resolve("qs", self.search), built)

    def test_home_paths_in_units(self):
        self.assertEqual(self.doctor.resolve("%h/.local/bin/drift-wallpaper", self.search), None)
        tool = self.program("home/.local/bin", "drift-wallpaper")
        self.assertEqual(self.doctor.resolve("%h/.local/bin/drift-wallpaper", self.search), tool)

    def test_the_idle_unit_finds_hypridle_in_usr_local_bin(self):
        self.assertEqual(self.doctor.unit_programs(REPO / "systemd/drift-idle.service"), ["hypridle"])
        self.link("drift-idle.service")
        out = self.check()
        self.assertIn("FAIL", out)
        self.assertIn("hypridle not found", out)
        self.program("/usr/local/bin", "hypridle")
        out = self.check()
        self.assertNotIn("FAIL", out)
        self.assertIn("every linked Drift unit finds its program", out)

    def test_a_link_to_a_unit_that_is_gone_is_left_out(self):
        # Between the pull and the install of an update that removes a unit: a stale link, no crash.
        self.link("drift-gone.service")
        self.assertNotIn("drift-gone", self.check())

    def check(self):
        import contextlib
        import io
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            self.doctor.check_unit_programs()
        return buf.getvalue()


class NoFixedPaths(unittest.TestCase):
    """docs/tasks/01: no fixed /usr/bin or /usr/local where Drift starts or looks for a program. What
    is left is a portable shebang or explained by a comment on that line or the one above."""

    def test_only_explained_paths(self):
        bad = []
        for top in ("systemd", "session", "hypr", "bin"):
            for f in sorted((REPO / top).rglob("*")):
                if not f.is_file() or "__pycache__" in f.parts:
                    continue
                lines = f.read_text(errors="replace").splitlines()
                for i, line in enumerate(lines):
                    if not re.search(r"/usr/bin/|/usr/local/", line) or line.startswith("#!/usr/bin/env "):
                        continue
                    prev = lines[i - 1].strip() if i else ""
                    if re.search(r"(^|\s)(#|--)", line) or prev.startswith(("#", "--")):
                        continue
                    bad.append(f"{f.relative_to(REPO)}:{i + 1}: {line.strip()}")
        self.assertEqual(bad, [])


if __name__ == "__main__":
    unittest.main()
