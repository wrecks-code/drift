"""`drift new` in a worktree (or any checkout other than the one linked into $HOME) only
scaffolds and writes the docs: nothing under $HOME, no systemctl. `drift update` installs the
part after the merge.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import io
import os
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest import mock

REPO = Path(__file__).parents[2]
sys.path.insert(0, str(REPO / "bin"))
sys.dont_write_bytecode = True
from drift_lib import install, new  # noqa: E402


def checkout(root, name, worktree=False):
    repo = root / name
    (repo / "bin").mkdir(parents=True)
    (repo / "bin/drift").write_text("#!/usr/bin/python3\n")
    if worktree:
        (repo / ".git").write_text(f"gitdir: {root}/main/.git/worktrees/{name}\n")
    else:
        (repo / ".git").mkdir()
    return repo


class InstallsHere(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.home = self.root / "home"
        (self.home / ".local/bin").mkdir(parents=True)
        self.main = checkout(self.root, "main")
        self.lane = checkout(self.root, "lane", worktree=True)

    def link(self, repo):
        os.symlink(repo / "bin/drift", self.home / ".local/bin/drift")

    def test_the_linked_checkout_installs_a_worktree_does_not(self):
        self.link(self.main)
        self.assertEqual(install.linked_checkout(self.home), self.main)
        self.assertTrue(install.installs_here(self.main, self.home))
        self.assertFalse(install.installs_here(self.lane, self.home))
        self.assertFalse(install.installs_here(checkout(self.root, "other"), self.home), "another clone")

    def test_nothing_linked_yet(self):
        self.assertIsNone(install.linked_checkout(self.home))
        self.assertTrue(install.installs_here(self.main, self.home), "the first install")
        self.assertFalse(install.installs_here(self.lane, self.home))

    def test_a_checkout_that_moved_counts_as_none(self):
        self.link(self.root / "gone")
        self.assertIsNone(install.linked_checkout(self.home))
        self.assertTrue(install.installs_here(self.main, self.home))


class NewInAWorktree(unittest.TestCase):
    def test_scaffolds_and_installs_nothing(self):
        with tempfile.TemporaryDirectory() as d:
            parts = Path(d) / "parts"
            parts.mkdir()
            with mock.patch.object(new, "LIVE", True), mock.patch.object(new, "PARTS", parts), \
                 mock.patch.object(new, "installs_here", return_value=False), \
                 mock.patch.object(new, "linked_checkout", return_value=Path("/home/u/Projects/drift")), \
                 mock.patch.object(new, "folder_qmldir", return_value="module qs.parts.probeWorktree\n"), \
                 mock.patch.object(new, "write_docs") as docs, mock.patch.object(new, "install") as inst, \
                 mock.patch.object(install, "run", side_effect=AssertionError("no command may run")):
                out = io.StringIO()
                with redirect_stdout(out):
                    new.new_part("widget", "ProbeWorktree", "Shows a probe")
            self.assertTrue((parts / "probeWorktree/part.json").is_file())
            docs.assert_called_once()
            inst.assert_not_called()
            self.assertIn("not installed", out.getvalue())
            self.assertIn("drift update", out.getvalue())
            self.assertNotIn("next:", out.getvalue())


if __name__ == "__main__":
    unittest.main()
