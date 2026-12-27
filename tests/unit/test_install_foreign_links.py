"""`drift install` removes only links Drift made; a user's own dangling link or unit stays.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import io
import os
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).parents[2]
sys.path.insert(0, str(ROOT / "bin"))
from drift_lib import install  # noqa: E402


class ForeignLinks(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)
        h = self.home
        for mod in (install,):
            for name, val in (("HOME", h), ("UNITS", h / ".config/systemd/user"), ("HYPR", h / ".config/hypr"),
                              ("QS_HOME", h / ".config/quickshell"), ("USER_WIDGETS", h / ".config/drift/widgets"),
                              ("LIVE", False)):
                if hasattr(mod, name):
                    p = mock.patch.object(mod, name, val)
                    p.start()
                    self.addCleanup(p.stop)
        self.bin = h / ".local/bin"
        self.bin.mkdir(parents=True)
        install.UNITS.mkdir(parents=True)
        self.other = install.REPO.parent / "other-project"  # a sibling of the checkout, never created

    def link(self, folder, name, target):
        l = folder / name
        os.symlink(target, l)
        return l

    def run_install(self):
        with redirect_stdout(io.StringIO()) as out, mock.patch.object(install, "run", return_value=(0, "")) as r:
            install.install([])
        return out.getvalue(), r

    def test_foreign_dangling_link_and_unit_survive(self):
        tool = self.link(self.bin, "mytool", self.other / "build/x")
        unit = self.link(install.UNITS, "mine.service", self.other / "mine.service")
        out, run = self.run_install()
        self.assertTrue(tool.is_symlink())
        self.assertTrue(unit.is_symlink())
        self.assertNotIn("stale", out)
        self.assertFalse([c for c in run.call_args_list if "disable" in c.args[0]], "no unit disabled")

    def test_sibling_with_the_repo_name_as_prefix_is_foreign(self):
        l = self.link(self.bin, "t", str(install.REPO) + "-fork/x")
        self.run_install()
        self.assertTrue(l.is_symlink())

    def test_dangling_link_into_the_repo_goes(self):
        l = self.link(self.bin, "gone", install.REPO / "bin/not-there")
        rel = self.link(self.bin, "gone-rel", os.path.relpath(install.REPO / "bin/not-there", self.bin))
        self.run_install()
        self.assertFalse(l.is_symlink())
        self.assertFalse(rel.is_symlink())


if __name__ == "__main__":
    unittest.main()
