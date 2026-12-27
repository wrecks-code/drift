"""A checkout that is not the one installed in the user's home (a clean test copy, a worktree)
writes nothing there, whatever HOME a test patches: once that folder is gone, a link into it
dangles and the live unit with it. The real home is faked here, and nothing touches the real one.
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
from drift_lib.registry import all_parts, registry  # noqa: E402


class Copies(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        base = Path(tmp.name)
        self.real, self.installed, self.copy = base / "home", base / "installed", base / "copy"
        for c in (self.installed, self.copy):
            (c / "bin").mkdir(parents=True)
            (c / "bin/drift").write_text("")
        (self.real / ".local/bin").mkdir(parents=True)
        os.symlink(self.installed / "bin/drift", self.real / ".local/bin/drift")
        self.calls = []
        for p in (mock.patch.object(install, "REAL_HOME", self.real), mock.patch.object(install, "HOME", self.real),
                  mock.patch.object(install, "home_path", lambda rel: self.real / rel),
                  mock.patch.object(install, "REPO", self.copy), mock.patch.object(install, "LIVE", True),
                  mock.patch.object(install, "run", lambda cmd, **kw: self.calls.append(cmd) or (0, ""))):
            p.start()
            self.addCleanup(p.stop)

    def written(self):
        return sorted(str(p.relative_to(self.real)) for p in self.real.rglob("*") if p.name != "drift" or ".local/bin" not in str(p))

    def test_a_copy_is_foreign_the_installed_checkout_is_not(self):
        self.assertTrue(install.foreign_to(self.real / ".config/systemd/user/x"))
        self.assertFalse(install.foreign_to(Path(tempfile.gettempdir()) / "elsewhere"))
        with mock.patch.object(install, "REPO", self.installed):
            self.assertFalse(install.foreign_to(self.real / ".config/systemd/user/x"))

    def test_the_drop_in_is_not_linked_from_a_copy(self):
        with redirect_stdout(io.StringIO()) as out:
            install.link_thp(260, "drift-notifications")
        self.assertFalse((self.real / ".config/systemd").exists(), out.getvalue())
        self.assertIn("not written", out.getvalue())

    def test_the_portals_file_is_not_written_from_a_copy(self):
        with redirect_stdout(io.StringIO()):
            install.write_portals()
        self.assertFalse((self.real / ".config").exists())

    def test_install_from_a_copy_writes_nothing_and_runs_nothing(self):
        before = self.written()
        with redirect_stdout(io.StringIO()) as out:
            install.install(all_parts(registry()))
        self.assertEqual(self.written(), before, out.getvalue())
        self.assertEqual(self.calls, [])
        self.assertIn("not installed", out.getvalue())

    def test_the_installed_checkout_still_links(self):
        with mock.patch.object(install, "REPO", self.installed), redirect_stdout(io.StringIO()):
            install.link_thp(260, "drift-notifications")
        link = self.real / install.thp_dropin("drift-notifications")[1]
        self.assertEqual(os.readlink(link), str(self.installed / install.thp_dropin("drift-notifications")[0]))


if __name__ == "__main__":
    unittest.main()
