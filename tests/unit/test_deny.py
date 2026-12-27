"""Words that must not leave this machine (bin/drift_lib/deny.py): the list, the tree, who commits, what
a push would publish, what `drift gh` would send. The words here are made up."""
import io
import os
import subprocess
import sys
import tempfile
import unittest
from contextlib import redirect_stderr
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).parents[2]
sys.path.insert(0, str(ROOT / "bin"))
from drift_lib import deny  # noqa: E402
from drift_lib.common import git_env  # noqa: E402

LIST = """# made up
Acme Widgets
box-7
/\\bjane\\.doe@/

"""


class Repo:
    """A git repository in a temp folder with an identity of its own."""

    def __init__(self, path, name="Dev", mail="dev@example.org"):
        self.path = Path(path)
        self.path.mkdir(parents=True, exist_ok=True)
        self.git("init", "-q", "-b", "main")
        self.git("config", "user.name", name)
        self.git("config", "user.email", mail)

    def git(self, *args):
        r = subprocess.run(["git", "-C", str(self.path), "-c", "core.hooksPath=/dev/null", *args], capture_output=True, text=True, env=git_env())
        assert r.returncode == 0, r.stderr
        return r.stdout.strip()

    def commit(self, name, text, message="a change"):
        (self.path / name).write_text(text)
        self.git("add", "-A")
        self.git("commit", "-q", "-m", message)
        return self.git("rev-parse", "HEAD")


class Deny(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="drift-deny-")
        self.addCleanup(tmp.cleanup)
        self.tmp = Path(tmp.name)
        self.list = self.tmp / "deny-words"
        self.list.write_text(LIST)
        env = mock.patch.dict(os.environ, {"DRIFT_DENY_WORDS": str(self.list)})
        env.start()
        self.addCleanup(env.stop)
        self.words = deny.load()

    def test_the_list(self):
        self.assertEqual([n for n, _, _ in self.words.entries], [2, 3, 4])
        self.assertEqual(self.words.lines("fine\nmade for ACME widgets on Box-71\n"), [(2, 2), (2, 3)])
        self.assertEqual(self.words.lines("jane.doe@example.org, xjane.doe@example.org"), [(1, 4)])
        self.assertEqual(deny.Words("/(/\nx y").broken[0][:7], "line 1:")
        self.list.unlink()
        self.assertIsNone(deny.load())

    def test_a_tree(self):
        (self.tmp / "tree").mkdir()
        for name, data in (("ok.md", b"nothing here"), ("bad.md", b"one\nbox-7\n"), ("box-7.txt", b""), ("p.png", b"\x89PNG\xff\x00acme widgets\x00box-7")):
            (self.tmp / "tree" / name).write_bytes(data)
        found = deny.file_problems(self.words, sorted((self.tmp / "tree").iterdir()))
        self.assertEqual([f.split("tree/")[1].split(": line")[0] for f in found], ["bad.md:2", "box-7.txt: its name", "p.png"])
        self.assertFalse([f for f in found if "acme" in f.lower()], "a hit names the list's line, never the word")

    def test_who_commits(self):
        # `git commit` hands its hooks the author in GIT_AUTHOR_*, and this suite runs in one.
        env = {k: v for k, v in git_env(GIT_CONFIG_GLOBAL="/dev/null").items() if not k.startswith(("GIT_AUTHOR", "GIT_COMMITTER"))}
        mine, other = Repo(self.tmp / "a"), Repo(self.tmp / "b", mail="jane.doe@example.org")
        self.assertEqual(deny.identity_problems(self.words, mine.path, env), [])
        self.assertEqual(len(deny.identity_problems(self.words, other.path, env)), 2)
        self.assertEqual(len(deny.identity_problems(self.words, mine.path, {**env, "GIT_AUTHOR_EMAIL": "jane.doe@example.org"})), 1)

    def published(self):
        """(a remote with one commit, a clone of it)"""
        up = Repo(self.tmp / "up")
        up.commit("a", "one")
        here = Repo(self.tmp / "here")
        here.git("remote", "add", "origin", str(up.path))
        here.git("pull", "-q", "origin", "main")
        return up, here

    def test_a_push_checks_every_new_commit(self):
        up, here = self.published()
        url = str(up.path)
        good = here.commit("a", "two")
        self.assertEqual(deny.push_problems(url, [good], here.path, self.words), [])
        here.commit("a", "box-7")
        gone = here.commit("a", "three")
        self.assertEqual(len(deny.push_problems(url, [gone], here.path, self.words)), 1, "a word a later commit removes is published too")
        here.git("reset", "-q", "--hard", good)
        self.assertEqual(len(deny.push_problems(url, [here.commit("a", "x", "for acme widgets")], here.path, self.words)), 1)
        here.git("reset", "-q", "--hard", good)
        here.git("config", "user.email", "jane.doe@example.org")
        self.assertEqual(len(deny.push_problems(url, [here.commit("a", "x")], here.path, self.words)), 1)
        # What the remote has already is not new.
        up.commit("a", "box-7")
        here.git("fetch", "-q", "origin")
        self.assertEqual(deny.push_problems(url, [here.git("rev-parse", "origin/main")], here.path, self.words), [])

    def test_a_push_of_another_history_is_refused_without_a_list(self):
        up, _ = self.published()
        old = Repo(self.tmp / "old")
        tip = old.commit("a", "years of work")
        # The old origin had it all: the remote-tracking branch says nothing about the new one.
        old.git("update-ref", "refs/remotes/origin/main", tip)
        found = deny.push_problems(str(up.path), [tip], old.path, None)
        self.assertEqual(len(found), 1)
        self.assertIn("another repository", found[0])

    def test_the_first_push_to_an_empty_remote(self):
        Repo(self.tmp / "empty")
        new = Repo(self.tmp / "new")
        self.assertEqual(deny.push_problems(str(self.tmp / "empty"), [new.commit("a", "one")], new.path, self.words), [])
        self.assertEqual(len(deny.push_problems(str(self.tmp / "empty"), [new.commit("b", "box-7")], new.path, self.words)), 1)

    def test_gh_sends_nothing_with_a_listed_word(self):
        body = self.tmp / "body.md"
        calls = []
        real = subprocess.run
        fake = lambda argv, **kw: (calls.append(argv), mock.Mock(returncode=0))[1] if argv[0] == "gh" else real(argv, **kw)  # noqa: E731
        with mock.patch.object(deny.subprocess, "run", fake), redirect_stderr(io.StringIO()) as err:
            body.write_text("seen on box-7")
            self.assertEqual(deny.gh_cmd(["issue", "create", "-t", "x", "--body-file", str(body)]), 1)
            self.assertEqual(deny.gh_cmd(["issue", "create", "-t", "x", f"--body-file={body}"]), 1)
            self.assertEqual(deny.gh_cmd(["issue", "comment", "1", "-b", "Acme Widgets"]), 1)
            with mock.patch.object(sys, "stdin", io.StringIO("box-7")):
                self.assertEqual(deny.gh_cmd(["issue", "create", "-F", "-"]), 1)
            self.assertEqual(calls, [])
            self.assertNotIn("Acme", err.getvalue())
            body.write_text("seen on a laptop")
            self.assertEqual(deny.gh_cmd(["issue", "create", "-t", "x", "-F", str(body)]), 0)
            self.assertEqual(len(calls), 1)


if __name__ == "__main__":
    unittest.main()
