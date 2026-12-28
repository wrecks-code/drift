"""The pre-commit hook's choice of suites (`drift test --staged`, `suites_for` in testing.py).
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import contextlib
import io
import os
import subprocess
import sys
import tempfile
import time
import unittest
from contextlib import contextmanager
from pathlib import Path
from unittest import mock

BIN = Path(__file__).parents[2] / "bin"
sys.path.insert(0, str(BIN))
from drift_lib import testing  # noqa: E402
from drift_lib.common import git_env  # noqa: E402
from drift_lib.testing import ALL, PART_BASE, SUITES, suites_for, suites_of  # noqa: E402

REPO = BIN.parent


class UnitPieces(unittest.TestCase):
    def test_the_pieces_are_the_whole_file(self):
        with tempfile.TemporaryDirectory(prefix="drift-pieces-") as tmp:
            Path(tmp, "test_x.py").write_text("import unittest\nclass Base:\n    def test_shared(self): pass\n"
                                              "class A(Base, unittest.TestCase):\n    def test_a(self): pass\n    def test_b(self): self.fail()\n"
                                              "class B(Base, unittest.TestCase):\n    def test_c(self): pass\n")
            ran, codes = [], []
            for k in range(6):
                r = subprocess.run([sys.executable, "-I", "-c", testing.UNIT_PIECE, tmp, "test_x.py", str(k), "6"], capture_output=True, text=True)
                ran += [line.split(")")[0] for line in r.stderr.splitlines() if line.startswith("test_") and " ... " in line]
                codes.append(r.returncode)
        self.assertEqual(sorted(ran), sorted(set(ran)))
        self.assertEqual(len(ran), 5)
        self.assertEqual(codes.count(1), 2, "the failing test, and the piece nothing is left for")

    def test_the_long_files_are_there(self):
        files = [p.name for p in (REPO / "tests/unit").glob("test_*.py")]
        self.assertLessEqual(set(testing.UNIT_PIECES), set(files))
        self.assertEqual(sorted({f for f, _, _ in testing.unit_jobs(files)}), sorted(files))


class Memory(unittest.TestCase):
    def test_a_suite_waits_for_memory_only_beside_another(self):
        gb = 2 ** 30
        with mock.patch.object(testing, "memory", lambda: (3 * gb, 32 * gb)):
            self.assertTrue(testing.memory_short())
            with mock.patch.dict(os.environ, {"DRIFT_TEST_FREE_GB": "2"}):
                self.assertFalse(testing.memory_short())
        with mock.patch.object(testing, "memory", lambda: (3 * gb, 8 * gb)):
            self.assertFalse(testing.memory_short(), "a small machine: a quarter of it")
        order = []
        with mock.patch.dict(testing.SUITES, {n: (lambda n=n: (order.append(n), time.sleep(0.2), order.append(n))) for n in ("one", "two")}), \
                mock.patch.object(testing, "memory_short", lambda: True), contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(testing.run_parallel(["one", "two"]), [])
        self.assertEqual(order, ["one", "one", "two", "two"])


class SuitesOf(unittest.TestCase):
    def test_docs_run_lint_only(self):
        self.assertEqual(suites_for(["docs/PROCESS.md", "docs/MEMORY.md", "README.md"]), ([], None))

    def test_a_part_runs_the_bar_settings_and_its_own_suite(self):
        for path in ("parts/time/part.json", "parts/time/defaults.js"):
            self.assertEqual(set(suites_of(path)), set(PART_BASE), path)
        self.assertIn("osd", suites_of("parts/osd/Settings.qml"))
        self.assertIn("wifiprompt", suites_of("parts/wifi/SecretPrompt.qml"))
        self.assertIn("bluetooth", suites_of("parts/bluetooth/PairCard.qml"))
        self.assertIn("bluetooth", suites_of("parts/quickSettings/BluetoothPage.qml"))
        self.assertIn("bluetooth", suites_of("parts/bluetooth/drift-bt-agent"))
        self.assertIn("notifications", suites_of("parts/notificationBell/Widget.qml"))
        # The bar's shell.qml loads these three; only the shells suite loads that.
        for path in ("parts/wifi/SecretPrompt.qml", "parts/bluetooth/PairPrompt.qml", "parts/sound/BluetoothSwitch.qml", "surfaces/osd/shell.qml"):
            self.assertIn("shells", suites_of(path), path)

    def test_a_part_runs_the_suites_whose_tests_import_it(self):
        """tests/qml/power/quicksettings.qml imports parts/quickSettings, tests/qml/notify/shell.qml parts/power."""
        self.assertIn("power", suites_of("parts/quickSettings/PowerPage.qml"))
        self.assertIn("notifications", suites_of("parts/power/Settings.qml"))
        self.assertIn("calm", suites_of("parts/privacyIndicator/Widget.qml"))

    def test_a_parts_drawing_runs_where_it_is_drawn(self):
        """The bar's or the settings app's suites, not both, and no self-test of the commands."""
        widget, page = suites_of("parts/time/Widget.qml"), suites_of("parts/time/Settings.qml")
        self.assertLessEqual({"unit", "barhost", *testing.BAR}, set(widget))
        self.assertFalse({"selftest", *testing.PAGES} & set(widget))
        self.assertLessEqual({"unit", *testing.PAGES}, set(page))
        self.assertFalse({"selftest", "bar", "popoutlayout"} & set(page))
        with mock.patch.object(testing, "page_types", lambda: {"Face"}):
            self.assertLess({"bar", "settingsapp"}, set(suites_of("parts/time/Face.qml")), "a type a page draws too")
        self.assertNotIn("selftest", suites_of("surfaces/osd/Card.qml"))
        self.assertIn("selftest", suites_of("surfaces/osd/drift-osd.js"))

    def test_a_part_file_linked_into_the_kit_is_kit_code(self):
        for path in ("parts/style/defaults.js", "parts/region/defaults.js", "parts/region/dates.js", "parts/power/defaults.js"):
            self.assertIn(path, testing.core_links(), path)
            self.assertEqual(suites_of(path), ALL, path)
        self.assertNotEqual(suites_of("parts/style/Settings.qml"), ALL)

    def test_part_json_names_the_suites_its_tests_import(self):
        """A part's `suites` lists every suite a test under tests/qml imports it in (beyond the
        part base and its own): the list a reader sees is the one the gate runs."""
        for pid, names in testing.imported_suites().items():
            missing = set(names) - set(PART_BASE) - {pid} - set(testing.declared_suites(pid))
            self.assertEqual(missing, set(), f"parts/{pid}/part.json: suites lacks {sorted(missing)}")

    def test_a_surface_runs_its_own_suite(self):
        self.assertIn("osd", suites_of("surfaces/osd/Card.qml"))
        self.assertIn("settingsapp", suites_of("surfaces/settings/Main.qml"))
        self.assertIn("notifications", suites_of("surfaces/bar/notifications/List.qml"))
        self.assertNotIn("notifications", suites_of("surfaces/dock/Dock.qml"))

    def test_longest_prefix_wins(self):
        self.assertEqual(suites_of("bin/drift_lib/testing.py"), ALL)
        self.assertIn("settingsapp", suites_of("bin/drift_lib/update.py"))

    def test_kit_and_unknown_files_run_everything(self):
        self.assertEqual(suites_for(["docs/a.md", "kit/qs/Appear.qml"]), (ALL, "kit/qs/Appear.qml"))
        self.assertEqual(suites_for(["somewhere/new.txt"]), (ALL, "somewhere/new.txt"))
        self.assertEqual(suites_of("parts/README.md"), ALL)
        self.assertEqual(suites_of("parts/idle/README.md"), (), "a part's reference runs lint only")

    def test_order_follows_suites(self):
        names, _ = suites_for(["tests/unit/x.py", "tests/qml/notify/shell.qml"])
        self.assertEqual(names, [n for n in SUITES if n in ("unit", "notifications")])

    def test_every_named_suite_exists(self):
        named = set(PART_BASE) | set(testing.SURFACE_BASE)
        named.update(n for f in (REPO / "parts").glob("*/part.json") for n in testing.part_suites(f.parent.name))
        named.update(n for v in testing.PREFIXES.values() if v is not ALL for n in v)
        self.assertEqual(named - set(SUITES), set())

    def test_every_tracked_file_has_an_answer(self):
        files = subprocess.run(["git", "ls-files"], cwd=REPO, env=git_env(), capture_output=True, text=True).stdout.split()
        for f in files:
            got = suites_of(f)
            self.assertTrue(got is ALL or all(n in SUITES for n in got), f)


class Staged(unittest.TestCase):
    def test_the_index_being_committed(self):
        """A commit's own index (GIT_INDEX_FILE, as `git commit -a` sets it) wins over the repo's."""
        with tempfile.TemporaryDirectory() as tmp:
            env = git_env(GIT_AUTHOR_NAME="t", GIT_AUTHOR_EMAIL="t@t", GIT_COMMITTER_NAME="t", GIT_COMMITTER_EMAIL="t@t")

            def git(*args, **kw):
                subprocess.run(["git", "-c", "core.hooksPath=/dev/null", "-c", "commit.gpgsign=false", *args],
                               cwd=tmp, env={**env, **kw}, check=True, capture_output=True)
            Path(tmp, "docs").mkdir()
            Path(tmp, "docs/a.md").write_text("a\n")
            git("init", "-q")
            git("add", "-A")
            git("commit", "-q", "-m", "a")
            Path(tmp, "docs/a.md").write_text("b\n")
            other = str(Path(tmp, "other-index"))
            git("read-tree", "HEAD", GIT_INDEX_FILE=other)
            git("add", "docs/a.md", GIT_INDEX_FILE=other)
            # Run from a hook (`drift test` in pre-commit), git's own variables point at Drift's repo.
            with mock.patch.object(testing, "TESTS", Path(tmp, "tests")), mock.patch.dict(os.environ, git_env(), clear=True):
                self.assertEqual(testing.staged_paths(), [])
                os.environ["GIT_INDEX_FILE"] = other
                self.assertEqual(testing.staged_paths(), ["docs/a.md"])


class Reports:
    """testing.report captured: [(level, text)]."""
    def setUp(self):
        self.got = []
        patcher = mock.patch.object(testing, "report", lambda level, text: self.got.append((level, text)))
        patcher.start()
        self.addCleanup(patcher.stop)

    def levels(self):
        return [level for level, _ in self.got]


@contextmanager
def no_home(*args, **kw):
    """temp_home without its stubs and compositor: a bare folder as HOME."""
    with tempfile.TemporaryDirectory() as home:
        yield [f"HOME={home}"]


class HeadlessResult(Reports, unittest.TestCase):
    def test_passed_checks_are_ok(self):
        testing.headless_result("suite (what)", "DRIFT-TEST RESULT pass=3 fail=0\n")
        self.assertEqual(self.got, [("ok", "suite (what): 3 passed")])

    def test_a_shell_that_quits_before_its_first_check_fails(self):
        testing.headless_result("suite (what)", "DRIFT-TEST RESULT pass=0 fail=0\n")
        self.assertEqual(self.levels(), ["FAIL"])
        self.assertIn("no check ran", self.got[0][1])

    def test_no_result_or_a_failed_check_fails(self):
        testing.headless_result("suite", "qs: crashed\n")
        testing.headless_result("suite", "DRIFT-TEST FAIL x\nDRIFT-TEST RESULT pass=3 fail=1\n")
        self.assertEqual(self.levels(), ["FAIL", "FAIL"])

    def test_a_runtime_error_fails_a_passing_run(self):
        for line in ("qml: TypeError: Cannot read property 'x' of undefined", "file.qml:3: ReferenceError: y is not defined",
                     "Unable to assign [undefined] to int", "Foo is not a type"):
            self.got.clear()
            testing.headless_result("suite (what)", f"{line}\nDRIFT-TEST RESULT pass=3 fail=0\n")
            self.assertEqual(self.levels(), ["FAIL"], line)
            self.assertIn("runtime errors", self.got[0][1])

    def test_a_missing_daemon_is_no_error(self):
        testing.headless_result("suite", " ERROR quickshell.service.pipewire.loop: Failed to connect pipewire context. Errno: 112\n"
                                         "DRIFT-TEST RESULT pass=3 fail=0\n")
        self.assertEqual(self.levels(), ["ok"])

    def test_every_runner_reads_runtime_errors(self):
        """The runners that once read no runtime errors: a TypeError fails each."""
        out = "qml: TypeError: oops\nDRIFT-TEST RESULT pass=3 fail=0\n"
        with mock.patch.object(testing, "run", return_value=(0, out)), mock.patch.object(testing, "temp_home", no_home), \
                mock.patch.object(testing, "registry", return_value={}), mock.patch.object(testing, "all_parts", return_value=[]):
            for name in ("motion", "calm", "services", "settings", "barnarrow", "bardefault", "barseparators", "barbaselinenormal"):
                self.got.clear()
                testing.SUITES[name]()
                self.assertEqual(self.levels(), ["FAIL"], name)


class Skips(Reports, unittest.TestCase):
    def test_a_python_skip_names_the_test_and_its_reason(self):
        out = ("test_a (test_hypr.Binds.test_a)\nDocstring. ... skipped 'no lua here'\n"
               "test_b (test_hypr.Binds.test_b) ... skipped 'no lua here'\n"
               "test_c (test_hypr.Binds.test_c) ... ok\n\nOK (skipped=2)\n")
        self.assertEqual(testing.python_skips(out), [("test_a", "no lua here"), ("test_b", "no lua here")])

    def test_skips_are_a_warn(self):
        testing.skip_warning("python unit tests", [("test_hypr.py", "no lua here")] * 3 + [("test_hyprquery.py", "needs qs")])
        self.assertEqual(self.levels(), ["WARN"])
        self.assertIn("4 skipped", self.got[0][1])
        self.assertIn("no lua here: test_hypr.py ×3", self.got[0][1])
        self.assertIn("needs qs: test_hyprquery.py", self.got[0][1])
        self.got.clear()
        testing.skip_warning("python unit tests", [])
        self.assertEqual(self.got, [])

    def test_a_node_skip_names_the_test(self):
        m = testing.NODE_SKIP.match("﹣ Launch.app starts a process (0.1ms) # needs a systemd user manager")
        self.assertEqual(m.groups(), ("Launch.app starts a process", "needs a systemd user manager"))

    def test_a_missing_test_tool_is_a_warn(self):
        """`drift test` without lua says so before it runs."""
        from drift_lib import deps
        with mock.patch.object(deps, "present", lambda e: e["id"] != "lua"):
            testing.test_tools()
        self.assertEqual(self.levels(), ["WARN"])
        self.assertIn("lua", self.got[0][1])

    def test_the_test_tools_are_one_group(self):
        from drift_lib import deps
        group = {e["id"] for e in deps.load()["deps"] if e.get("group") == "test"}
        self.assertEqual(group, {"sway", "lua", "qmlformat", "qsb", "node", "dbus-run-session", "shellcheck"})


if __name__ == "__main__":
    unittest.main()
