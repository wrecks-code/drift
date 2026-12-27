"""`repo_files` (bin/drift_lib/lint.py): lint walks the files of this repo, never a worktree or ignored folder below it.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

BIN = Path(__file__).parents[2] / "bin"
sys.path.insert(0, str(BIN))
from drift_lib import lint  # noqa: E402


def make_repo(root, git):
    # The fake folder is a worktree twice over: it has a .git of its own and sits in the named folder.
    (root / "parts").mkdir(parents=True)
    (root / "parts" / "a.qml").write_text("x\n")
    (root / ".gitignore").write_text(lint.WORKTREE + "/\n")
    fake = root / lint.WORKTREE / "issue-1"
    (fake / "parts").mkdir(parents=True)
    os.symlink("nowhere", fake / "dangling")          # a dangling link of another session
    (fake / "parts" / "b.qml").write_text("y\n")      # a file other rules would read
    (fake / ".git").write_text("gitdir: elsewhere\n")  # what a worktree has
    if git:
        subprocess.run(["git", "init", "-q", str(root)], check=True)


class RepoFiles(unittest.TestCase):
    def check(self, git):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d).resolve()
            make_repo(root, git)
            old = lint.REPO
            lint.REPO = root
            try:
                names = {str(f.relative_to(root)) for f in lint.repo_files()}
                self.assertIn("parts/a.qml", names)
                self.assertFalse([n for n in names if n.startswith(".claude")], names)
                self.assertEqual([f for f in lint.repo_files() if f.is_symlink() and not f.exists()], [])
                self.assertEqual([f.name for f in lint.repo_files(root / "parts")], ["a.qml"])
            finally:
                lint.REPO = old

    def test_in_a_git_checkout(self):
        self.check(True)

    def test_in_a_copy_without_git(self):
        self.check(False)


if __name__ == "__main__":
    unittest.main()
