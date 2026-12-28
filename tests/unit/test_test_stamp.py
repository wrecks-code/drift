"""`drift test` runs no full run twice on the same code: the trees passing full runs tested are
kept; a full run or --staged on one stops, a changed file or --force runs. --commit, --changed and
--staged test a clean copy of what is committed or staged, never the working copy.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import io
import os
import subprocess
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest import mock

BIN = Path(__file__).parents[2] / "bin"
sys.path.insert(0, str(BIN))
from drift_lib import common, testing  # noqa: E402
from drift_lib.common import git_env  # noqa: E402


class Stamp(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="drift-stamp-")
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.repo = self.root / "repo"
        (self.repo / "tests").mkdir(parents=True)
        (self.repo / "a.txt").write_text("a\n")
        (self.repo / ".gitignore").write_text("*.log\n")
        env = git_env(GIT_AUTHOR_NAME="t", GIT_AUTHOR_EMAIL="t@t", GIT_COMMITTER_NAME="t", GIT_COMMITTER_EMAIL="t@t")
        for args in (["init", "-q"], ["add", "-A"], ["commit", "-q", "-m", "x"]):
            subprocess.run(["git", *args], cwd=self.repo, env=env, check=True, capture_output=True)
        self.ran = []
        for name, value in (("TESTS", self.repo / "tests"), ("PASSED", self.root / "state/test-passed"), ("STAGED_PASSED", self.root / "state/staged-passed"),
                            ("lint", lambda: self.ran.append("lint")),
                            ("run_parallel", lambda names: self.ran.append(tuple(names)) or [])):
            p = mock.patch.object(testing, name, value)
            p.start()
            self.addCleanup(p.stop)
        p = mock.patch.object(common, "fails", 0)
        p.start()
        self.addCleanup(p.stop)
        # These run inside a clean copy under the gate: the variable is set explicitly per case.
        p = mock.patch.dict(os.environ)
        p.start()
        self.addCleanup(p.stop)
        os.environ.pop("DRIFT_CLEAN_COPY", None)

    def run_tests(self, **kw):
        self.ran.clear()
        out = io.StringIO()
        with redirect_stdout(out):
            testing.tests(**kw)
        return out.getvalue()

    def test_the_tree_follows_the_working_copy(self):
        first = testing.work_tree()
        self.assertRegex(first, r"^[0-9a-f]{40}$")
        self.assertEqual(testing.work_tree(), first)
        (self.repo / "x.log").write_text("ignored\n")
        self.assertEqual(testing.work_tree(), first)
        (self.repo / "new.txt").write_text("new\n")
        self.assertNotEqual(testing.work_tree(), first)

    def test_a_second_full_run_on_the_same_code_is_skipped(self):
        self.run_tests()
        self.assertIn("lint", self.ran)
        self.assertTrue(testing.PASSED.exists())
        self.assertIn("passed on this code before", self.run_tests())
        self.assertEqual(self.ran, [])
        self.run_tests(force=True)
        self.assertIn("lint", self.ran)

    def test_a_working_copy_stamp_is_no_pass_for_a_commit(self):
        """A pass that needs an ignored file stamps the working tree; the commit with that tree is
        still run in a clean copy, which holds no such file."""
        (self.repo / "needed.log").write_text("ok\n")  # ignored, read by the run
        self.run_tests()
        tree = testing.work_tree()
        self.assertEqual(tree, testing.git_out("rev-parse", "HEAD^{tree}"))
        self.assertTrue(testing.passed_before(tree))
        self.assertFalse(testing.passed_before(tree, clean=True))
        copies = []
        with mock.patch.object(testing, "test_in_clean_copy", lambda sha, args, what, retry=False: copies.append(what) or True):
            self.run_tests(commit="HEAD")
            self.assertEqual(len(copies), 1)
            out = self.run_tests(staged=True)
            self.assertEqual(len(copies), 2, out)
        self.assertIn("passed on this code before", self.run_tests())

    def test_a_clean_stamp_skips_everything(self):
        with mock.patch.dict(os.environ, {"DRIFT_CLEAN_COPY": "1"}):
            self.run_tests()
        self.assertEqual(testing.PASSED.read_text(), testing.work_tree() + " clean\n")
        with mock.patch.object(testing, "test_in_clean_copy", side_effect=AssertionError):
            self.assertIn("passed on the staged code before", self.run_tests(staged=True))
            self.assertIn("passed on", self.run_tests(commit="HEAD"))
        self.assertIn("passed on this code before", self.run_tests())
        # A later plain run does not take the mark away.
        testing.mark_passed(testing.work_tree(), clean=False)
        self.assertTrue(testing.passed_before(testing.work_tree(), clean=True))

    def test_a_clean_copy_run_trusts_only_a_clean_stamp(self):
        self.run_tests()  # a working-copy stamp
        with mock.patch.dict(os.environ, {"DRIFT_CLEAN_COPY": "1"}):
            self.assertNotIn("passed on this code before", self.run_tests())
            self.assertIn("lint", self.ran)

    def test_a_change_runs_again(self):
        self.run_tests()
        (self.repo / "a.txt").write_text("changed\n")
        self.run_tests()
        self.assertIn("lint", self.ran)

    def test_only_a_passing_full_run_counts(self):
        self.run_tests(only=["unit"])
        self.assertFalse(testing.PASSED.exists())
        self.run_tests(static=True)
        self.assertFalse(testing.PASSED.exists())
        with mock.patch.object(common, "fails", 1):
            self.run_tests()
        self.assertFalse(testing.PASSED.exists())

    def test_several_trees_are_kept(self):
        for i in range(testing.PASSED_KEEP + 5):
            testing.mark_passed(f"{i:040x}")
        trees = testing.passed_trees()
        self.assertEqual(len(trees), testing.PASSED_KEEP)
        self.assertEqual(trees[-1], f"{testing.PASSED_KEEP + 4:040x}")
        self.assertTrue(testing.passed_before(f"{testing.PASSED_KEEP + 4:040x}"))
        self.assertFalse(testing.passed_before(f"{0:040x}"))
        testing.mark_passed(f"{10:040x}")
        self.assertEqual(testing.passed_trees()[-1], f"{10:040x}")
        self.assertEqual(len(testing.passed_trees()), testing.PASSED_KEEP)

    def test_an_old_single_line_file_still_counts(self):
        testing.PASSED.parent.mkdir(parents=True)
        testing.PASSED.write_text(testing.work_tree() + "\n")
        self.assertIn("passed on this code before", self.run_tests())
        self.assertFalse(testing.passed_before(testing.work_tree(), clean=True))


# A stand-in for bin/drift inside the clean copy: `test` passes only when needed.txt is there and
# says "ok", and it logs its arguments to $DRIFT_FAKE_LOG.
FAKE_DRIFT = """#!/usr/bin/env python3
import os
import sys
from pathlib import Path
copy = Path(__file__).resolve().parents[1]
open(os.environ["DRIFT_FAKE_LOG"], "a").write(" ".join(sys.argv[1:]) + "\\n")
needed = copy / "needed.txt"
sys.exit(0 if needed.is_file() and needed.read_text() == "ok\\n" else 1)
"""


class CleanCopy(unittest.TestCase):
    """--commit and --staged run the commit's own `drift test` in a clean copy."""

    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="drift-clean-test-")
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.repo = self.root / "repo"
        (self.repo / "tests").mkdir(parents=True)
        (self.repo / "tests/keep").write_text("")
        (self.repo / "bin").mkdir()
        (self.repo / "bin/drift").write_text(FAKE_DRIFT)
        # Run from the pre-commit hook, git's variables would point every call here at the real repo.
        p = mock.patch.dict(os.environ, {**git_env(), "DRIFT_FAKE_LOG": str(self.root / "ran.log")}, clear=True)
        p.start()
        self.addCleanup(p.stop)
        # The clean copies go here, so the test sees them gone.
        p = mock.patch.object(tempfile, "tempdir", str(self.root))
        p.start()
        self.addCleanup(p.stop)
        self.env = git_env(GIT_AUTHOR_NAME="t", GIT_AUTHOR_EMAIL="t@t", GIT_COMMITTER_NAME="t", GIT_COMMITTER_EMAIL="t@t")
        self.git("init", "-q")
        self.git("add", "-A")
        self.git("commit", "-q", "-m", "x")
        for name, value in (("TESTS", self.repo / "tests"), ("PASSED", self.root / "state/test-passed"), ("STAGED_PASSED", self.root / "state/staged-passed")):
            p = mock.patch.object(testing, name, value)
            p.start()
            self.addCleanup(p.stop)
        p = mock.patch.object(common, "fails", 0)
        p.start()
        self.addCleanup(p.stop)

    def git(self, *args):
        return subprocess.run(["git", "-c", "core.hooksPath=/dev/null", *args], cwd=self.repo, env=self.env,
                              check=True, capture_output=True, text=True).stdout

    def run_tests(self, **kw):
        out = io.StringIO()
        with mock.patch.object(common, "fails", 0), redirect_stdout(out):
            testing.tests(**kw)
            fails = common.fails
        return fails, out.getvalue()

    def ran(self):
        log = self.root / "ran.log"
        return log.read_text().splitlines() if log.exists() else []

    def test_a_file_never_added_fails_the_commit(self):
        (self.repo / "needed.txt").write_text("ok\n")  # here, but not committed
        fails, out = self.run_tests(commit="HEAD")
        self.assertEqual(fails, 1, out)
        self.assertIn("clean copy", out)
        self.assertEqual(self.ran(), ["test"])
        self.git("add", "needed.txt")
        self.git("commit", "-q", "-m", "needed")
        self.assertEqual(self.run_tests(commit="HEAD")[0], 0)
        # The copy is gone, and git knows no worktree but the repo.
        self.assertEqual(self.git("worktree", "list", "--porcelain").count("worktree "), 1)
        self.assertEqual(list(self.root.glob("drift-clean-*")), [])

    def test_a_passing_commit_is_not_tested_twice(self):
        (self.repo / "needed.txt").write_text("ok\n")
        self.git("add", "needed.txt")
        self.git("commit", "-q", "-m", "needed")
        # The copy's own `drift test` keeps the tree; here the stand-in does not, so mark it.
        testing.mark_passed(self.git("rev-parse", "HEAD^{tree}").strip(), clean=True)
        fails, out = self.run_tests(commit="HEAD")
        self.assertEqual((fails, self.ran()), (0, []), out)
        self.run_tests(commit="HEAD", force=True)
        self.assertEqual(self.ran(), ["test --force"])

    def test_staged_tests_the_index_not_the_working_copy(self):
        (self.repo / "needed.txt").write_text("bad\n")
        self.git("add", "needed.txt")
        (self.repo / "needed.txt").write_text("ok\n")  # the fix, left unstaged
        fails, out = self.run_tests(staged=True)
        self.assertEqual(fails, 1, out)
        self.git("add", "needed.txt")
        self.assertEqual(self.run_tests(staged=True)[0], 0)
        # The index and HEAD are as they were: the commit tested is one nothing points to.
        self.assertEqual(self.git("rev-list", "--count", "HEAD").strip(), "1")
        self.assertIn("A  needed.txt", self.git("status", "--porcelain"))

    def test_changed_runs_the_suites_of_what_the_commit_changes_since_main(self):
        """The pre-push hook's --changed: lint plus the suites of the files changed since the
        commit left origin/main; everything when a file maps to no rule or there is no origin/main."""
        (self.repo / "needed.txt").write_text("ok\n")
        self.git("add", "needed.txt")
        self.git("commit", "-q", "-m", "needed")
        fails, out = self.run_tests(changed="HEAD")
        self.assertEqual((fails, self.ran()), (0, ["test"]), out)
        self.assertIn(f"no {testing.GATE_BASE}", out)
        self.git("update-ref", "refs/remotes/origin/main", "HEAD")
        base = self.git("rev-parse", "HEAD").strip()
        self.git("checkout", "-q", "-b", "issue/1-x")
        (self.repo / "docs").mkdir()
        (self.repo / "docs/A.md").write_text("a\n")
        self.git("add", "-A")
        self.git("commit", "-q", "-m", "docs")
        self.run_tests(changed="HEAD")
        self.assertEqual(self.ran()[-1], "test lint")
        (self.repo / "tests/unit").mkdir()
        (self.repo / "tests/unit/test_x.py").write_text("")
        self.git("add", "-A")
        self.git("commit", "-q", "-m", "unit")
        fails, out = self.run_tests(changed="HEAD")
        self.assertEqual((fails, self.ran()[-1]), (0, "test lint unit"), out)
        self.assertIn("2 file(s) changed since origin/main", out)
        # main moved meanwhile with a file no rule maps: the branch's own changes decide, also after
        # it merged main.
        self.git("checkout", "-q", "--detach", base)
        (self.repo / "other.txt").write_text("x\n")
        self.git("add", "-A")
        self.git("commit", "-q", "-m", "main moved")
        self.git("update-ref", "refs/remotes/origin/main", "HEAD")
        self.git("checkout", "-q", "issue/1-x")
        self.run_tests(changed="HEAD")
        self.assertEqual(self.ran()[-1], "test lint unit")
        self.git("merge", "-q", "--no-edit", "origin/main")
        self.run_tests(changed="HEAD")
        self.assertEqual(self.ran()[-1], "test lint unit")
        (self.repo / "a.txt").write_text("x\n")
        self.git("add", "-A")
        self.git("commit", "-q", "-m", "a file no rule maps")
        fails, out = self.run_tests(changed="HEAD", force=True)
        self.assertEqual(self.ran()[-1], "test --force")
        self.assertIn("a.txt is under no narrower rule", out)
        # A tree the full run passed in a clean copy is not run again.
        testing.mark_passed(self.git("rev-parse", "HEAD^{tree}").strip(), clean=True)
        n = len(self.ran())
        self.assertIn("passed on", self.run_tests(changed="HEAD")[1])
        self.assertEqual(len(self.ran()), n)
        out = io.StringIO()
        with redirect_stdout(out):
            self.assertFalse(testing.tests(changed="no-such-thing"))

    def test_an_unknown_commit(self):
        out = io.StringIO()
        with redirect_stdout(out):
            self.assertFalse(testing.tests(commit="no-such-thing"))


class PrePush(unittest.TestCase):
    """hooks/pre-push tests each ref's tip being pushed (what it changes since main; all of it
    with DRIFT_FULL_GATE=1), skips a deleted ref, and fails if one fails. First, once, `drift deny` on the refs."""

    def push(self, lines, fail="", full=None):
        with tempfile.TemporaryDirectory(prefix="drift-prepush-") as tmp:
            repo = Path(tmp)
            (repo / "bin").mkdir()
            log = repo / "ran.log"
            (repo / "bin/drift").write_text(f'#!/bin/sh\necho "$*" >>{log}\ncat >>{log}\n'
                                            f'case "$*" in *"{fail or "-"}"*) [ -n "{fail}" ] && exit 1;; esac\nexit 0\n')
            (repo / "bin/drift").chmod(0o755)
            subprocess.run(["git", "init", "-q"], cwd=repo, env=git_env(), check=True)
            hook = Path(__file__).parents[2] / "hooks/pre-push"
            env = {k: v for k, v in git_env().items() if k != "DRIFT_FULL_GATE"}
            if full is not None:
                env["DRIFT_FULL_GATE"] = full
            r = subprocess.run(["sh", str(hook), "origin", "url"], cwd=repo, env=env, input="".join(lines),
                               capture_output=True, text=True)
            ran = log.read_text().splitlines() if log.exists() else []
            # First the check of what the push would publish, with the whole ref list on stdin.
            self.assertEqual(ran[:1 + len(lines)], ["deny --push url", *(x.rstrip() for x in lines)])
            return r.returncode, ran[1 + len(lines):]

    def test_each_pushed_commit(self):
        a, b, zero = "a" * 40, "b" * 40, "0" * 40
        code, ran = self.push([f"refs/heads/x {a} refs/heads/x {zero}\n", f"(delete) {zero} refs/heads/old {b}\n",
                               f"refs/heads/y {b} refs/heads/y {a}\n"])
        # stdin stays with the hook: `drift test` reads nothing of the ref list.
        self.assertEqual((code, ran), (0, [f"test -q --changed {a}", f"test -q --changed {b}"]))

    def test_the_full_gate_on_request(self):
        a, zero = "a" * 40, "0" * 40
        self.assertEqual(self.push([f"refs/heads/x {a} refs/heads/x {zero}\n"], full="1"), (0, [f"test -q --commit {a}"]))
        self.assertEqual(self.push([f"refs/heads/x {a} refs/heads/x {zero}\n"], full="0"), (0, [f"test -q --changed {a}"]))

    def test_a_push_to_main_starts_the_full_run_after_it(self):
        a, b = "a" * 40, "b" * 40
        self.assertEqual(self.push([f"refs/heads/x {a} refs/heads/main {b}\n"]), (0, [f"test -q --changed {a}", f"test -q --daily soon {a}"]))
        self.assertEqual(self.push([f"refs/heads/x {a} refs/heads/main {b}\n"], fail=a), (1, [f"test -q --changed {a}"]))

    def test_one_failing_commit_fails_the_push(self):
        a, b = "a" * 40, "b" * 40
        code, ran = self.push([f"refs/heads/x {a} refs/heads/x {b}\n", f"refs/heads/y {b} refs/heads/y {a}\n"], fail=a)
        self.assertEqual((code, len(ran)), (1, 2))

    def test_a_refused_word_ends_it(self):
        a, zero = "a" * 40, "0" * 40
        self.assertEqual(self.push([f"refs/heads/x {a} refs/heads/x {zero}\n"], fail="deny"), (1, []))


if __name__ == "__main__":
    unittest.main()
